extends "res://tests/TestCase.gd"
## BM11.4: the life of a property with residents on its lots, refusals, growth, and what a later
## deck does to the paths and fences it is built over. The town and the lawn are the fixtures of
## BM3.1 and BM6.2b.

const Town := preload("res://tests/test_bm3_1_b.gd")
const Lawn := preload("res://tests/test_bm6_2b_r.gd")
const FencePlatforms := preload("res://systems/interaction/build_mode/bm6_3_i/FencePlatforms.gd")
const LOT := Town.LOT
const OTHER_LOT := Town.OTHER_LOT


func _took(fixture: Object) -> void:
	for failure: String in fixture.get("_failures"):
		check_true(false, "fixture: " + failure)


# --- a property and the people on its lots ----------------------------------------


func _addresses(lots: ParcelManager) -> Array:
	var out: Array = [lots.get_communities().map(func(c: Dictionary) -> StringName: return c["id"])]
	for lot in lots.get_parcels():
		out.append([lot.id, lot.community_id])
	return out


func test_build_move_and_remove_with_residents() -> void:
	var town := Town.new()
	town._town()
	var lots := town._parcels
	var sim := SimService.new()
	get_tree_root().add_child(sim)
	sim.refresh_parcels()
	for i in 3:
		sim.run_demand_pass()
	var people := func() -> Array:
		sim.refresh_parcels()
		var out: Array = [sim.get_household_count(), sim.get_agent_count(), sim.get_capacity()]
		for i in lots.get_count():
			out.append(sim.get_parcel_population(i))
		return out
	var living: Array = people.call()
	check_true(living[0] > 0, "people live on the lots")
	var names := _addresses(lots)
	var empty := town._town_content()
	var members := town._build_property()
	var ids: Array[StringName] = [members[0].id, members[1].id]
	check_eq(people.call(), living, "a garage is no second household")
	check_eq([lots.get_buildings_for(LOT), lots.get_buildings_for(OTHER_LOT)], [ids, [] as Array[StringName]], "one lot is taken")
	var built := town._town_content()
	var request := town._accept({"kind": &"relocate", "building_id": ids[0], "registry": town._registry, "terrain": town._ground,
		"parcel_id": OTHER_LOT, "transform": Transform3D(Basis(Vector3.UP, PI), Vector3(68, 0, 0))})
	check_true(CommandStack.commit(BuildingProperty.command(request)), "moved")
	check_eq([lots.get_buildings_for(LOT), lots.get_buildings_for(OTHER_LOT)], [[] as Array[StringName], ids], "source vacant, destination taken")
	check_eq([people.call(), _addresses(lots)], [living, names], "same people, lots and community")
	# Save and load with the residents in place.
	var moved := town._town_content()
	var sections := [lots.save_state().duplicate(true), town._registry.save_state().duplicate(true), sim.save_state().duplicate(true)]
	check_eq([lots.load_state(sections[0]), town._registry.load_state(sections[1]), sim.load_state(sections[2])], [OK, OK, OK], "loaded")
	check_eq(town._town_content(), moved, "the same property")
	check_eq([people.call(), _addresses(lots)], [living, names], "and the same people")
	check_eq(lots.get_property(OTHER_LOT)["accessory_ids"], [ids[1]] as Array[StringName], "the garage still belongs to it")
	CommandStack.clear()
	check_true(CommandStack.commit(BuildingProperty.demolish(town._registry, town._registry.get_instance(ids[0]))), "demolished")
	check_true(lots.get_buildings_for(OTHER_LOT).is_empty() and town._registry.get_count() == 0, "house and garage are gone")
	check_eq([people.call(), _addresses(lots)], [living, names], "the lot and its people stay")
	check_true(CommandStack.undo(), "undo")
	check_eq(town._town_content(), moved, "exactly as before")
	check_true(built["rows"].size() == 2 and empty["rows"].is_empty(), "two buildings all along")
	sim.free()
	town._leave_town()
	_took(town)


func test_a_changed_lot_refuses_an_old_proposal() -> void:
	var town := Town.new()
	town._town()
	var lots := town._parcels
	var request := {"parts": [town._new_part(town._design("House", 10, 8, 2), Vector2(-8, 0)), town._new_part(town._design("Garage", 6, 6), Vector2(10, 5))],
		"expected_parcel_revision": lots.get_parcel_revision(LOT)}
	request = town._accept(request)
	check_true(BuildingProperty.quote(request)["can_apply"], "fits, its warnings accepted")
	var before := town._town_content()
	lots.touch(LOT)
	var quote := BuildingProperty.quote(request)
	check_true(BuildingLotPolicy.CODE_STALE_TARGET in quote["codes"] and quote["stale"], "the lot changed meanwhile")
	check_false(CommandStack.commit(BuildingProperty.command(request)), "refused, although the warnings were accepted")
	check_eq(town._town_content(), before, "nothing changed")
	request["expected_parcel_revision"] = lots.get_parcel_revision(LOT)
	check_true(CommandStack.commit(BuildingProperty.command(town._accept(request))), "looked at again, it is built")
	town._leave_town()
	_took(town)


# --- scenario lots ---------------------------------------------------------------


## The five lots of a shipped scenario with one house of its own.
func test_a_scenario_refuses_what_does_not_fit() -> void:
	var town := Town.new()
	town._town()
	var lots := town._parcels
	lots.clear()
	var scenarios := ScenarioService.new()
	get_tree_root().add_child(scenarios)
	check_true(scenarios.start_scenario(&"campus_housing_renewal"), "the scenario starts")
	check_eq([lots.get_count(), town._registry.get_count(), lots.get_community_count()], [5, 3, 1], "its lots and buildings")
	var free := lots.get_parcel(&"campus_res_3")
	var taken := lots.get_parcel(&"campus_res_1")
	check_true(free != null and taken != null and free.get_building_ids().is_empty() and taken.get_building_ids().size() == 1, "one free, one taken")
	var before := [town._registry.save_state(), lots.save_state(), EconomyManager.get_balance_cents()]
	var tries := [
		["a taken lot", taken, taken.get_centroid() + Vector2(0, 8), 6.0],
		["over the lot line", free, free.get_centroid() + Vector2(18, 0), 10.0],
		["larger than the lot", free, free.get_centroid(), 60.0],
	]
	for row: Array in tries:
		var request := town._accept(town._new_part(town._design("House", row[3], 8, 1), row[2], (row[1] as ZoneParcel).id))
		check_false(BuildingProperty.quote(request)["can_apply"], "%s: %s" % [row[0], BuildingProperty.quote(request)["reason"]])
		check_false(CommandStack.commit(BuildingProperty.command(request)), "%s is refused" % row[0])
	check_eq([town._registry.save_state(), lots.save_state(), EconomyManager.get_balance_cents()], before, "nothing changed")
	check_true(lots.is_auto_fill_locked() and not lots.is_auto_fill_enabled(ZoneParcel.Zone.RESIDENTIAL), "homes do not grow by themselves here")
	var good := town._accept(town._new_part(town._design("House", 10, 8, 1), free.get_centroid(), free.id))
	check_true(CommandStack.commit(BuildingProperty.command(good)), "a house that fits: %s" % BuildingProperty.quote(good)["reason"])
	check_eq(free.get_building_ids().size(), 1, "on its lot")
	scenarios.free()
	CommandStack.clear()
	town._leave_town()
	_took(town)


# --- growth ----------------------------------------------------------------------


func test_growth_leaves_a_property_and_its_lot_alone() -> void:
	var town := Town.new()
	town._town()
	town._build_property()
	var pool := DistrictBuildingPool.new()
	check_true(pool.add_entry(&"small", &"", &"")["ok"], "one design may grow")
	var context := {"seed": 7, "rules": {"setback_m": 0.0}, "candidates": [{
		"key": DistrictBuildingGrowthPolicy.design_key(&"small", &"a", &"b"), "template_id": &"small", "variant_id": &"a", "colorway_id": &"b",
		"family": &"small", "use_tag": &"residential", "height_m": 6.0,
		"footprint": PackedVector2Array([Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4)])}]}
	var reasons := func() -> Dictionary:
		var out := {}
		for step: Dictionary in DistrictBuildingGrowthPolicy.plan(pool, town._parcels.get_parcels(), context).get("steps", []):
			out[StringName(str(step["parcel_id"]))] = StringName(str(step["reason"]))
		return out
	var first: Dictionary = reasons.call()
	check_eq(first, {LOT: DistrictBuildingGrowthPolicy.REASON_PROTECTED, OTHER_LOT: DistrictBuildingGrowthPolicy.REASON_CHOSEN}, "ours is protected, the vacant one grows")
	# Moved away, its old lot may grow and the new one may not.
	var house := town._registry.get_all()[0]
	var move := town._accept({"kind": &"relocate", "building_id": house.id, "registry": town._registry, "terrain": town._ground,
		"parcel_id": OTHER_LOT, "transform": Transform3D(Basis(Vector3.UP, PI), Vector3(68, 0, 0))})
	check_true(CommandStack.commit(BuildingProperty.command(move)), "moved")
	var then: Dictionary = reasons.call()
	check_eq(then, {LOT: DistrictBuildingGrowthPolicy.REASON_CHOSEN, OTHER_LOT: DistrictBuildingGrowthPolicy.REASON_PROTECTED}, "the two lots have changed places")
	town._leave_town()
	_took(town)


# --- a deck that came later --------------------------------------------------------


func _rows(lawn: Object) -> Array:
	return lawn._ribbons.get_ribbons(Lawn.EVERYWHERE).map(func(row: Dictionary) -> Array: return [row["points"], row["print"]])


func _is_paved(lawn: Object, at: Vector2) -> bool:
	return not (lawn._ribbons.get_path_surface_at(at) as Dictionary).is_empty()


func test_a_later_deck_interrupts_a_path_and_gives_it_back() -> void:
	var lawn := Lawn.new()
	lawn._begin()
	lawn._draw([Vector2(-14, 9), Vector2(22, 9)])
	var bare := _rows(lawn)
	check_eq(bare.size(), 1, "one path")
	# Without a deck a house beside the path changes nothing.
	var plain: BuildingInstance = lawn._with_porch(Vector2(4, 3), {})
	lawn._ribbons.follow_buildings()
	check_eq(_rows(lawn), bare, "a house without a deck beside it")
	lawn._registry.remove(plain.id)
	var home: BuildingInstance = lawn._with_porch(Vector2(4, 3), {&"deck_raised": {}})
	var floors: Array[PackedVector2Array] = []
	for porch: Dictionary in PathDoors.porches(home):
		for piece: Dictionary in porch["floors"]:
			floors.append(piece["outline"])
	var box := Rect2(floors[0][0], Vector2.ZERO)
	for outline in floors:
		for point in outline:
			box = box.expand(point)
	# Put the house so that its deck lies right over the path.
	lawn._registry.move(home.id, home.transform.translated(Vector3(0, 0, 9.0 - box.get_center().y)))
	lawn._ribbons.follow_buildings()
	var middle := Vector2(box.get_center().x, 9.0)
	check_false(_is_paved(lawn, middle), "no path under the deck")
	check_true(_is_paved(lawn, Vector2(-13, 9)) and _is_paved(lawn, Vector2(21, 9)), "it goes on at both sides")
	check_eq(_rows(lawn).size(), 2, "two pieces")
	check_eq(lawn._network.get_segments().size(), 1, "the path itself is whole")
	var with_deck := _rows(lawn)
	# A freshly loaded district draws the same.
	var other := PathRibbons.new()
	other.setup(lawn._network)
	check_eq(other.get_ribbons(Lawn.EVERYWHERE).map(func(row: Dictionary) -> Array: return [row["points"]]), with_deck.map(func(row: Array) -> Array: return [row[0]]), "loaded anew")
	other.close()
	lawn._registry.move(home.id, home.transform.translated(Vector3(0, 0, -60)))
	lawn._ribbons.follow_buildings()
	check_eq(_rows(lawn), bare, "the house moves away: the path is as it was")
	lawn._registry.move(home.id, home.transform.translated(Vector3(0, 0, 60)))
	lawn._ribbons.follow_buildings()
	check_eq(_rows(lawn), with_deck, "and back")
	lawn._registry.remove(home.id)
	lawn._ribbons.follow_buildings()
	check_eq(_rows(lawn), bare, "without the house it is whole again")
	lawn._end()
	_took(lawn)


func test_a_path_to_the_steps_stays_and_a_high_balcony_does_nothing() -> void:
	var lawn := Lawn.new()
	lawn._begin()
	var home: BuildingInstance = lawn._with_porch(Vector2.ZERO, {&"porch_covered": {}})
	var foot := Vector2.INF
	var out := Vector2.ZERO
	for porch: Dictionary in PathDoors.porches(home):
		for door: Dictionary in porch["doors"]:
			if door["open"]:
				foot = Vector2(door["foot"].x, door["foot"].z)
				out = door["out"]
	check_true(foot.is_finite(), "the porch has steps")
	lawn._draw([foot + out * 9.0, foot])
	var rows := _rows(lawn)
	check_eq(rows.size(), 1, "one whole path")
	var line: PackedVector2Array = rows[0][0]
	var gap := minf(line[0].distance_to(foot), line[-1].distance_to(foot))
	check_true(gap < PathDoors.LANDING_M + 0.05, "it still ends at the steps (%.2f m)" % gap)
	lawn._registry.remove(home.id)
	lawn._ribbons.follow_buildings()
	check_eq(_rows(lawn).map(func(row: Array) -> PackedVector2Array: return row[0]), [line], "with and without the porch the same line")
	# A path under a high balcony, whichever came first.
	lawn._draw([Vector2(-30, -30), Vector2(30, -30)])
	var open := _rows(lawn)
	var high: BuildingInstance = lawn._with_porch(Vector2.ZERO, {&"balcony_plain": {}})
	var floor: Dictionary = PathDoors.porches(high)[0]
	var under: PackedVector2Array = floor["floors"][0]["outline"]
	check_true(int(floor["level"]) > 0, "a balcony upstairs")
	lawn._registry.move(high.id, high.transform.translated(Vector3(0, 0, -30.0 - (under[0].y + under[2].y) * 0.5)))
	lawn._ribbons.follow_buildings()
	check_eq(_rows(lawn), open, "people and paths pass under it")
	lawn._end()
	_took(lawn)


func test_a_later_deck_interrupts_a_fence() -> void:
	var lawn := Lawn.new()
	lawn._begin()
	var decks := FencePlatforms.new()
	check_eq(decks.changes().size(), 0, "no houses yet")
	var plain: BuildingInstance = lawn._with_porch(Vector2(40, 0), {})
	check_eq(decks.changes().size(), 0, "a house without a deck is no news")
	var home: BuildingInstance = lawn._with_porch(Vector2.ZERO, {&"deck_raised": {}})
	var first := decks.changes()
	var middle := Vector2.ZERO
	for porch: Dictionary in PathDoors.porches(home):
		var outline: PackedVector2Array = porch["floors"][0]["outline"]
		middle = (outline[0] + outline[2]) * 0.5
	check_true(first.size() == 1 and first[0].has_point(middle), "a deck came: its place is told")
	check_eq(decks.changes().size(), 0, "once")
	var line := Rect2(middle - Vector2(9, 0), Vector2(18, 0)).grow(0.5)
	var blocked := decks.blocks(line, 1.0)
	check_true(blocked.is_valid() and blocked.call(middle), "no fence on the deck")
	check_false(blocked.call(middle + Vector2(-30, 0)), "only there")
	# The opening reaches from rim to rim, with the post right outside.
	var across := PackedVector2Array([middle - Vector2(9, 0), middle + Vector2(9, 0)])
	var holes := decks.holes(across, 1.0)
	check_true(not holes.is_empty(), "the fence opens")
	var from := INF
	var to := -INF
	for hole in holes:
		check_eq(hole["form"], &"gap", "without a gate")
		from = minf(from, hole["from_m"])
		to = maxf(to, hole["to_m"])
	var rim := INF
	var far := -INF
	for porch: Dictionary in PathDoors.porches(home):
		for piece: Dictionary in porch["floors"]:
			for point: Vector2 in piece["outline"]:
				if absf((piece["outline"][0].y + piece["outline"][2].y) * 0.5 - middle.y) < 0.5:
					rim = minf(rim, point.x - across[0].x)
					far = maxf(far, point.x - across[0].x)
	check_almost(from, rim - FencePlatforms.POST, 0.03, "from the one rim")
	check_almost(to, far + FencePlatforms.POST, 0.03, "to the other")
	check_true(decks.holes(PackedVector2Array([Vector2(150, 150), Vector2(160, 150)]), 1.0).is_empty(), "none far away")
	check_false(decks.blocks(Rect2(150, 150, 4, 4), 1.0).is_valid(), "nothing far away")
	lawn._registry.move(home.id, home.transform.translated(Vector3(0, 0, -50)))
	check_eq(decks.changes().size(), 2, "it moved: the old place and the new")
	check_true(not decks.blocks(line, 1.0).is_valid() or not decks.blocks(line, 1.0).call(middle), "the old place is free")
	lawn._registry.remove(home.id)
	check_eq(decks.changes().size(), 1, "it is gone")
	check_eq(plain.id in lawn._registry.get_all().map(func(one: BuildingInstance) -> StringName: return one.id), true, "the other house stands")
	lawn._end()
	_took(lawn)


# --- the round end of a street on a slope ------------------------------------------


func test_the_ring_of_a_round_end_goes_under_the_sidewalk() -> void:
	var head := {"origin": Vector2.ZERO, "axis": Vector2.RIGHT, "at": PackedFloat32Array([0.0, 10.0, 10.5]), "rise": PackedFloat32Array([0.0, -1.0, -1.1])}
	check_almost(RoadIntersectionBuilder.head_rise(head, Vector2(10.5, 3)), -1.1, 0.0001, "the seam is where it was")
	for d: float in [0.3, 1.0, 2.0]:
		var street := -1.1 - 0.2 * d
		check_true(RoadIntersectionBuilder.head_rise(head, Vector2(10.5 + d, 3)) < street - 0.05, "below the street's sidewalk %.1f m on" % d)
	check_eq(RoadIntersectionBuilder.head_rise({}, Vector2(12, 3)), 0.0, "flat ground is untouched")
