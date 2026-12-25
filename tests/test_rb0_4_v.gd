extends "res://tests/TestCase.gd"

const Fixture := preload("res://tests/acceptance/road_building/rb0_mobility/turn.gd")


func test_left_turn_demand() -> void:
	var f := Fixture.new()
	var sample := Fixture.NORTH * 0.5
	var green := f.pixel(sample)
	check_true(green.g > green.r and green.a > 0.0, "empty exit painted green")
	for demand: float in [0.0, 450.0, 2700.0]:
		f.traffic.clear_load()
		check_eq(f.traffic.add_trip(&"west", &"north", demand), demand > 0, "positive trips only")
		f.traffic.settle()
		check_eq(f.traffic.get_volume(&"approach", 1), demand, "eastbound approach volume")
		check_eq(f.traffic.get_volume(&"exit", 1), demand, "left-turn volume")
		check_eq(f.traffic.get_volume(&"exit", -1), 0.0, "opposing lane unused")
		var s := demand / 3600.0
		var x := demand / 1800.0
		var approach := f.service.get_edge_speed(&"approach")
		var speed := f.service.get_edge_speed(&"exit")
		var delay := f.service.get_intersection_delay(&"t")
		var commute := f.service.get_commute_index(Fixture.WEST, Fixture.NORTH)
		var color := f.pixel(sample)
		check_almost(approach, 10.0 / (1.0 + 0.15 * pow(s, 4)), 0.00001, "approach m/s")
		check_almost(speed, 10.0 / (1.0 + 0.15 * pow(x, 4)), 0.00001, "exit m/s")
		check_almost(delay, 2.0 * s + s * s, 0.00001, "T delay uses incoming load")
		check_almost(f.traffic.get_saturation(&"exit"), x, 0.00001, "exit saturation")
		check_almost(commute, 16.0 / (80.0 / approach + 80.0 / speed + delay),
				0.0001, "commute adds T delay once")
		if x > 1.0:
			check_true(color.r > color.g and color.a > 0.0, "overloaded exit painted red")
		else:
			check_eq(color, green, "empty and light demand share overlay color")
		print("RB0 left turn · %.0f vph · %.6f → %.6f m/s · %.6f s · %.3f v/c · %.6f index · #%s"
				% [demand, approach, speed, delay, f.traffic.get_saturation(&"exit"),
				commute, color.to_html()])
	f.service.free()


func test_motor_route_cannot_use_shorter_private_walk() -> void:
	var f := Fixture.new()
	check_true(f.lanes.is_junction(&"t"), "three arms")
	check_eq(f.lanes.get_capacity(&"approach|1"), 3600.0, "two lanes eastbound")
	check_eq(f.lanes.get_capacity(&"exit|1"), 1800.0, "one lane northbound")
	check_eq(f.lanes.find_route(&"west", &"north"), [&"approach|1", &"exit|1"], "left turn")
	check_eq(f.lanes.get_edge_count(), 6, "only three motor links")
	check_true(f.segments[2].is_private(), "walk is on a lot")
	check_almost(f.service.get_route_length(Fixture.WEST, Fixture.NORTH), sqrt(12800.0),
			0.01, "the shorter diagonal is traversable on foot")
	check_eq(f.service.get_edge_speed(&"diagonal"), 0.0, "no motor speed")
	check_eq(f.pixel(Vector2(-40, -40)).a, 0.0, "no motor overlay for the walk")
	f.service.free()


func test_rebuild_carries_surviving_load_and_drops_unreachable_trip() -> void:
	var f := Fixture.new()
	var curb := f.walk.get_node_id_for_key("approach|L|0")
	check_true(curb > 0, "known curb")
	check_true(f.traffic.add_trip(&"west", &"north", 2700.0), "left turn")
	check_true(f.traffic.add_trip(&"t", &"east", 450.0), "straight")
	f.traffic.set_edge_volume(&"approach", -1, 75.0)
	f.traffic.settle()
	f.traffic.advance_tick()
	check_eq(f.traffic.get_trip_count(), 2, "both routes present")
	check_eq(f.traffic.get_volume(&"straight", 1), 450.0, "eastbound load before cut")
	var revision := f.lanes.get_revision()
	f.disconnect_east()
	check_eq(f.lanes.get_revision(), revision + 1, "one rebuild")
	check_eq(f.walk.get_node_id_for_key("approach|L|0"), curb, "stable curb")
	check_false(f.lanes.is_junction(&"t"), "degree recomputed")
	check_eq(f.traffic.get_tick_count(), 1, "tick retained")
	check_eq(f.traffic.get_trip_count(), 1, "unreachable trip removed")
	check_eq(f.traffic.get_volume(&"straight", 1), 0.0, "old volume removed")
	check_eq(f.service.get_edge_speed(&"straight"), 0.0, "edge speed removed")
	check_eq(f.service.get_intersection_delay(&"east"), 0.0, "old delay removed")
	check_eq(f.pixel(Vector2(40, 0)).a, 0.0, "old overlay removed")
	check_eq(f.traffic.get_volume(&"exit", 1), 2700.0, "same edge keeps volume immediately")
	f.traffic.step()
	check_eq(f.traffic.get_volume(&"approach", -1), 75.0, "manual load persists")
	check_eq(f.traffic.get_volume(&"exit", 1), 2700.0, "rerouted exactly once")
	f.service.free()


func test_saved_mill_has_routes_without_assigned_demand() -> void:
	var ids := Ids.snapshot()
	var network := RoadNetwork.new()
	network.set_emissions_enabled(false)
	check_eq(network.load_state(RoadBaselineFixture.district().get_section(&"roads")), OK, "Mill")
	var lanes := LaneGraph.new()
	lanes.build(network.get_nodes(), network.get_segments())
	var traffic := TrafficSim.new()
	traffic.setup(lanes)
	for i in 20:
		traffic.advance_tick()
	check_eq(lanes.find_route(&"west", &"east").size(), 2, "through junction")
	check_eq(traffic.get_trip_count(), 0, "network alone generates no trips")
	check_eq(traffic.get_average_saturation(), 0.0, "no manual volume either")
	check_eq(traffic.get_edge_speed_ratio(&"frontage"), 1.0, "free-flow prediction")
	check_eq(traffic.get_intersection_delay(&"junction"), 0.0, "no delay")
	network.free()
	Ids.restore(ids)
