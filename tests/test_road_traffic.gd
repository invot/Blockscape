extends "res://tests/TestCase.gd"

const Traffic := preload("res://systems/roads/RoadTraffic.gd")

class Registry:
	var rows: Array[BuildingInstance] = []
	var revision := 0

	func get_revision() -> int:
		return revision

	func get_all() -> Array[BuildingInstance]:
		return rows

	func add_house(x: float, z: float, floors := 1) -> void:
		var place := BuildingInstance.new()
		place.transform.origin = Vector3(x, 0, z)
		place.blueprint = BuildingBlueprint.new()
		for i in floors:
			var floor_data := FloorData.new()
			floor_data.rect_walls(Rect2(0, 0, 14, 10))
			place.blueprint.floors.append(floor_data)
		rows.append(place)
		revision += 1


func _road(net: RoadNetwork, start: Vector3, end: Vector3, profile := &"street") -> RoadSegment:
	var a := net.add_node(start)
	var b := net.add_node(end)
	return net.add_segment(a.id, b.id, RoadProfileLibrary.picker_profile(profile))


func test_living_streets_track_floor_area_and_silent_relocation() -> void:
	var previous := ServiceLocator.get_service(&"buildings")
	var registry := Registry.new()
	ServiceLocator.register(&"buildings", registry)
	var net := RoadNetwork.new()
	var traffic := Traffic.new()
	get_tree_root().add_child(traffic)
	_road(net, Vector3(-90, 0, 0), Vector3(90, 0, 0))
	_road(net, Vector3(-199, 0, 191), Vector3(199, 0, 191), &"avenue")
	var original := net.capture_state()
	traffic.rebuild(net, {})
	var empty := traffic.get_vehicle_counts()
	check_true(empty.parked > 0 and empty.through > 0, "residential parking and through stream")
	for x in [-60.0, -20.0, 20.0, 60.0]:
		registry.add_house(x, 16.0)
	traffic._process(1.0)
	var homes := traffic.get_vehicle_counts()
	check_true(homes.local > empty.local, "nearby homes add local trips")
	check_eq(homes.through, empty.through, "distant homes do not feed the avenue")
	registry.rows.clear()
	for x in [-60.0, -20.0, 20.0, 60.0]:
		registry.add_house(x, 16.0, 9)
	traffic._process(1.0)
	var towers := traffic.get_vehicle_counts()
	check_true(towers.local > homes.local, "taller buildings generate more trips at equal building count")
	check_eq(towers.parked, empty.parked, "growth never consumes parking bands")
	for place in registry.rows:
		place.transform.origin.z = 171
	registry.revision += 1
	traffic._process(1.0)
	var moved := traffic.get_vehicle_counts()
	check_eq(moved.local, empty.local, "silent move clears old demand")
	check_true(moved.through > empty.through, "relocation adds avenue trips")
	registry.rows.clear()
	registry.revision += 1
	traffic._process(1.0)
	check_eq(traffic.get_vehicle_counts(), empty, "removal restores baseline")
	check_eq(traffic.get_child_count(), empty.parked + empty.through + empty.local, "retired meshes are removed")
	check_eq(net.capture_state(), original, "cosmetic trips do not mutate graph or save")
	net.clear()
	traffic.rebuild(net, {})
	check_eq(traffic.get_child_count(), 0, "no traffic after clearing roads")
	check_eq(traffic.get_vehicle_counts(), {"local": 0, "through": 0, "parked": 0}, "stale counts cleared")
	traffic.free()
	net.free()
	ServiceLocator.unregister(&"buildings", registry)
	if previous != null:
		ServiceLocator.register(&"buildings", previous)


func test_residential_circuits_obey_clock_and_use_only_travel_lanes() -> void:
	var previous := ServiceLocator.get_service(&"buildings")
	var registry := Registry.new()
	ServiceLocator.register(&"buildings", registry)
	var net := RoadNetwork.new()
	var traffic := Traffic.new()
	get_tree_root().add_child(traffic)
	_road(net, Vector3(-65, 0, 0), Vector3(65, 0, 0), &"street_narrow")
	_road(net, Vector3(-65, 0, 35), Vector3(65, 0, 35), &"walkway")
	for i in 8:
		registry.add_house(i * 16.0 - 56.0, 15.0, 8)
	traffic.rebuild(net, {})
	var speed := GameClock.get_speed_index()
	var count := int(traffic.get_vehicle_counts().local)
	check_true(count > 3, "several vehicles enter a populated block")
	if count > 0:
		var car: MeshInstance3D = traffic._driving[0].car
		var start := car.position
		GameClock.set_speed(0)
		traffic._process(0.6)
		check_eq(car.position, start, "paused traffic stays in place")
		GameClock.set_speed(1)
		traffic._process(0.05)
		var slow := car.position.distance_to(start)
		var middle := car.position
		GameClock.set_speed(2)
		traffic._process(0.05)
		check_almost(car.position.distance_to(middle), 2.0 * slow, 0.04, "time multiplier")
		var lane_error := 0.0
		var closest := INF
		var maximum_step := 0.0
		for tick in 230:
			var last := car.position
			traffic._process(0.1)
			maximum_step = maxf(maximum_step, last.distance_to(car.position))
			for i in traffic._driving.size():
				var p: Vector3 = traffic._driving[i].car.position
				if absf(p.x) < 60.0:
					lane_error = maxf(lane_error, minf(absf(p.z + 2.7), absf(p.z - 0.3)))
				for j in i:
					closest = minf(closest, p.distance_to(traffic._driving[j].car.position))
		check_lt(lane_error, 0.02, "one-sided parking offsets both travel bands")
		check_true(closest > 2.4, "no overlapping opposing cars")
		check_lt(maximum_step, 1.4, "turns and loop seam are continuous")
	GameClock.set_speed(speed)
	traffic.free()
	net.free()
	ServiceLocator.unregister(&"buildings", registry)
	if previous != null:
		ServiceLocator.register(&"buildings", previous)


func test_junction_turns_and_density_cap() -> void:
	var junction := RoadNetwork.new()
	var center := junction.add_node(Vector3.ZERO)
	var street := RoadProfileLibrary.picker_profile(&"street")
	for direction in [Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT, Vector3.BACK]:
		var end := junction.add_node(direction * 55.0)
		junction.add_segment(center.id, end.id, street)
	var paths := Traffic.StreetCircuit.build(junction, {}, {})
	check_eq(paths.size(), 1, "four dead ends join the same right-turn circuit")
	if not paths.is_empty():
		var nearest := INF
		var path := paths[0]
		var clock := Traffic.Circuit.new(path)
		var slowest := INF
		var fastest := 0.0
		for i in ceili(path.get_baked_length()):
			nearest = minf(nearest, path.sample_baked(i).length())
		for i in range(1, clock.times.size()):
			var speed := clock.interval / (clock.times[i] - clock.times[i - 1])
			slowest = minf(speed, slowest)
			fastest = maxf(speed, fastest)
		check_true(nearest > 2.4, "turns stay clear of the crossing centre")
		check_true(slowest < 3.0 and fastest > 6.0, "tight turns slow the stream")
	junction.free()

	var previous := ServiceLocator.get_service(&"buildings")
	var registry := Registry.new()
	ServiceLocator.register(&"buildings", registry)
	var net := RoadNetwork.new()
	var traffic := Traffic.new()
	get_tree_root().add_child(traffic)
	for z in range(-160, 161, 32):
		_road(net, Vector3(-188, 0, z), Vector3(188, 0, z))
		for x in range(-160, 161, 40):
			registry.add_house(x, z + 15.0, 14)
	traffic.rebuild(net, {})
	var counts := traffic.get_vehicle_counts()
	check_eq(counts.local, Traffic.MAX_LOCAL, "dense districts respect moving budget")
	check_true(counts.parked <= Traffic.MAX_PARKED, "parking is independently bounded")
	var before: MeshInstance3D = traffic._driving[0].car
	var position := before.position
	var current_speed := GameClock.get_speed_index()
	GameClock.set_speed(0)
	registry.revision += 1
	traffic._process(0.5)
	check_eq(traffic.get_vehicle_counts(), counts, "refresh is deterministic")
	check_eq(traffic._driving[0].car, before, "refresh retains existing instances")
	check_eq(before.position, position, "no jump during refresh")
	GameClock.set_speed(current_speed)
	traffic.free()
	net.free()
	ServiceLocator.unregister(&"buildings", registry)
	if previous != null:
		ServiceLocator.register(&"buildings", previous)
