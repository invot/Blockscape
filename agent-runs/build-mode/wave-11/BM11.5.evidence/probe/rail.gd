extends "res://agent-runs/build-mode/wave-7/BM6.2b.evidence/probe/gate_world.gd"
## BM11.5: a porch with a rail all round and no way down, 16 people sent out of the house and
## to it by the game's own clock; then the same porch gets steps. rail.gd <seed>

var _through := 0
var _last := {}
var _house: BuildingInstance


func _count(_n: int) -> void:
	var rails: PackedVector2Array = PathDoors.porches(_house)[0]["rails"]
	for slot in crowd._slots.high_water:
		var at := crowd._slots.position[slot]
		if _last.has(slot) and _last[slot] != at:
			for k in range(0, rails.size(), 2):
				_through += int(Geometry2D.segment_intersects_segment(_last[slot], at, rails[k], rails[k + 1]) != null)
		_last[slot] = at
	_looks += 1


func run() -> void:
	rng.seed = int(arg(1, "5"))
	await setup(Rect2(-90, -90, 180, 170), Vector2(24, 36), 2_000_000_000)
	var lot: ZoneParcel = null
	for item in lots():
		if lot == null or item.get_centroid().length() < lot.get_centroid().length():
			lot = item
	for other in lots().filter(func(one: ZoneParcel) -> bool: return one != lot).slice(0, 24):
		build_on(other, custom(_refusals + lots().size()))
	crowd = main.find_children("*", "CrowdRenderer", true, false)[0]
	var tester: Object = Rig.new()
	service = tester._spawn_sim(16)
	var ids: Array = tester._add_walkers(service, 16)
	if EventBus.sim_tick.is_connected(service._on_sim_tick):
		EventBus.sim_tick.disconnect(service._on_sim_tick)
	crowd.set_service(service)
	var mobility: MobilityService = ServiceLocator.get_service(&"mobility")
	for way: String in ["none", "stair"]:
		GameClock.set_speed(0)
		if _house != null:
			while lane.registry.get_instance(_house.id) != null and CommandStack.can_undo():
				CommandStack.undo()
		var plan := design("House", [[Rect2(0, 0, 11, 7), 0, 2, {"roof": "gable"}]])
		Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
		plan.rebuild_cells()
		put(plan, &"porch_covered", 0, 5.5, {"width_m": 6.0, "depth_m": 2.0, "lift_m": 0.14, "connection": way})
		_house = build_on(lot, plan)
		await calm()
		var home := Vector2(_house.transform.origin.x, _house.transform.origin.z)
		var far := home
		for other in lane.registry.get_all():
			var there := Vector2(other.transform.origin.x, other.transform.origin.z)
			if there.distance_to(home) < 70.0 and there.distance_to(home) > far.distance_to(home):
				far = there
		if way == "none":
			for i in 16:
				service.get_table().set_plan_position(ids[i], home if i < 8 else far)
			crowd._slots.setup(crowd.get_max_visible())
			GameClock.set_speed(1)
			crowd.crowd_resampled.connect(_count)
			await ticks(40)
			for i in 16:
				service.get_table().set_plan_position(ids[i], far if i < 8 else home)
		_last.clear()
		_through = 0
		GameClock.set_speed(3)
		for route: Dictionary in [mobility.get_walk_route(home, far), mobility.get_walk_route(far, home)]:
			print("INFO %s: reachable %s, blocked '%s', %.0f m" % [way, route["reachable"], route["blocked"], route["metres"]])
		await ticks(1800)
		var there := 0
		var kept := 0
		for i in 16:
			var at := crowd._slots.position[crowd._slots.slot_of(ids[i])]
			there += int(at.distance_to(far if i < 8 else home) < 0.2)
			kept += int(i < 8 and at.distance_to(home) < 0.2)
		print("RESULT porch with way down '%s': through the rail %d, arrived %d of 16, still in the house %d" % [way, _through, there, kept])
		GameClock.set_speed(0)
		var ahead := home + lot.frontage_dir * 8.0
		if way == "none":
			var middle := Vector2.ZERO
			for i in range(8, 16):
				middle += crowd._slots.position[crowd._slots.slot_of(ids[i])] / 8.0
			print("INFO they wait around %s, %.1f m from the middle of the house; feet at %.2f, ground %.2f" % [middle, middle.distance_to(home),
					crowd._slots.ground_y[crowd._slots.slot_of(ids[8])], TerrainService.get_surface_height_at(middle.x, middle.y)])
			ahead = middle
		rig.set_view(ground(ahead.x, ahead.y), rad_to_deg(atan2(-lot.frontage_dir.x, -lot.frontage_dir.y)) + 215.0, 25.0, 13.0)
		await frames(40)
		await shot("rail_" + way)
