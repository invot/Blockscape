extends "res://agent-runs/build-mode/wave-7/BM6.2b.evidence/probe/gate_world.gd"
## A deck over a standing fence and path, saved and loaded: the same picture and rows. Then 16 people
## between that house and one down the street: nobody walks through the rail of the deck.

const Ways := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformWays.gd")
var _through := 0
var _last := {}
var _rails := PackedVector2Array()


func _count(_n: int) -> void:
	for slot in crowd._slots.high_water:
		var now := crowd._slots.position[slot]
		if _last.has(slot) and _last[slot] != now:
			for k in range(0, _rails.size(), 2):
				_through += int(Geometry2D.segment_intersects_segment(_last[slot], now, _rails[k], _rails[k + 1]) != null)
		_last[slot] = now
	_looks += 1


func run() -> void:
	rng.seed = 5
	await setup(Rect2(-90, -90, 180, 170), Vector2(24, 36), 2_000_000_000)
	var lot: ZoneParcel = null
	for item in lots():
		if lot == null or item.get_centroid().length() < lot.get_centroid().length():
			lot = item
	for other in lots().filter(func(one: ZoneParcel) -> bool: return one != lot).slice(0, 10):
		build_on(other, custom(_refusals + lots().size()))
	var plan := design("House", [[Rect2(0, 0, 11, 7), 0, 2, {"roof": "gable"}]])
	Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
	plan.rebuild_cells()
	put(plan, &"deck_raised", 0, 5.5, {})
	var trial := build_on(lot, plan)
	check(trial != null, "a house with a raised deck fits")
	var row: Dictionary = PathDoors.porches(trial)[0]
	var box := Rect2(trial.transform.origin.x, trial.transform.origin.z, 0, 0)
	_rails = row["rails"]
	box = Rect2(_rails[0], Vector2.ZERO)
	for p in _rails:
		box = box.expand(p)
	var m := box.get_center()
	var out := (m - Vector2(trial.transform.origin.x, trial.transform.origin.z)).normalized().snapped(Vector2.ONE)
	CommandStack.undo()
	await calm()
	var fences: FenceField = ServiceLocator.get_service(&"fences")
	check(CommandStack.commit(fences.build_fence(&"picket", 1.0, PackedVector2Array([m + out.orthogonal() * 9.0, m - out.orthogonal() * 9.0]))), "a fence stands first")
	var house := build_on(lot, plan)
	check(house != null, "the deck comes over it")
	await calm()
	var id := house.id
	print("INFO deck ", box, " house ", house.transform.origin, " fence ", fences.get_fences()[0])
	await _see(m, house, "before")
	var had := [str(fences.save_state()), str(PathDoors.porches(house)), str(house.transform)]
	check(SaveService.save_slot(&"deckfence") == OK and SaveService.load_slot(&"deckfence") == OK, "saved and loaded")
	await calm()
	fences = ServiceLocator.get_service(&"fences")
	house = lane.registry.get_instance(id)
	var now := [str(fences.save_state()), str(PathDoors.porches(house)), str(house.transform)]
	for i in 3:
		check(had[i] == now[i], "%s the same after loading" % ["fences", "deck", "place"][i])
	await _see(m, house, "loaded")
	crowd = main.find_children("*", "CrowdRenderer", true, false)[0]
	var tester: Object = Rig.new()
	service = tester._spawn_sim(16)
	var ids: Array = tester._add_walkers(service, 16)
	if EventBus.sim_tick.is_connected(service._on_sim_tick):
		EventBus.sim_tick.disconnect(service._on_sim_tick)
	crowd.set_service(service)
	var home := Vector2(house.transform.origin.x, house.transform.origin.z)
	var far := home
	for other in lane.registry.get_all():
		var there := Vector2(other.transform.origin.x, other.transform.origin.z)
		if there.distance_to(home) < 70.0 and there.distance_to(home) > far.distance_to(home):
			far = there
	for i in 16:
		service.get_table().set_plan_position(ids[i], home if i < 8 else far)
	crowd._slots.setup(crowd.get_max_visible())
	crowd.crowd_resampled.connect(_count)
	GameClock.set_speed(1)
	await ticks(40)
	for i in 16:
		service.get_table().set_plan_position(ids[i], far if i < 8 else home)
	_last.clear()
	_through = 0
	GameClock.set_speed(3)
	await ticks(int(arg(1, "1800")))
	var there := 0
	for i in 16:
		there += int(crowd._slots.position[crowd._slots.slot_of(ids[i])].distance_to(far if i < 8 else home) < 0.2)
	check(_through == 0, "through the rail of the deck: %d; arrived %d of 16" % [_through, there])


func _see(m: Vector2, house: BuildingInstance, name: String) -> void:
	var out := (m - Vector2(house.transform.origin.x, house.transform.origin.z)).normalized()
	rig.set_view(ground(m.x, m.y), rad_to_deg(atan2(out.x, out.y)) + 25.0, 30.0, 14.0)
	await frames(50)
	await shot("deckfence_" + name)
