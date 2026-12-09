extends "res://tests/TestCase.gd"
## Lane V — P3.3 mobility: sidewalk graph, lane graph, traffic flow, service.
##
## Every fixture is built from data/ RoadNode/RoadSegment/RoadProfile directly, so
## no test depends on the road lane's scene, tool or autoload state. The one scene
## test instantiates MobilityRoot.tscn exactly as Main does and frees it again.

const ROOT_SCENE := "res://systems/mobility/MobilityRoot.tscn"


# --- required behaviours ----------------------------------------------------

func test_disconnected_sidewalks_return_an_empty_path() -> void:
	var a := _node(&"a", Vector2.ZERO)
	var b := _node(&"b", Vector2(40.0, 0.0))
	var first := _segment(&"seg_first", a, b, _street(1))
	var c := _node(&"c", Vector2(0.0, 100.0))
	var d := _node(&"d", Vector2(40.0, 100.0))
	var second := _segment(&"seg_second", c, d, _street(1))
	var graph := SidewalkGraph.new()
	graph.build(_nodes([a, b, c, d]), _segments([first, second]))

	check_true(graph.has_graph(), "two roads produced a sidewalk graph")
	var path := graph.find_path(Vector2(0.2, -4.4), Vector2(0.2, 95.6))
	check_eq(path.size(), 0, "a disconnected pair returns an empty path, not an error")
	check_eq(graph.find_path_ids(Vector2(0.2, -4.4), Vector2(0.2, 95.6)).size(), 0, "no id path either")
	check_true(graph.find_path(Vector2(0.2, -4.4), Vector2(39.8, -4.4)).size() > 1, "within one road it routes")

	var service := _service(graph, LaneGraph.new(), TrafficSim.new())
	check_eq(service.get_sidewalk_path(Vector2(0.2, -4.4), Vector2(0.2, 95.6)).size(), 0, "service answers empty")
	check_almost(service.get_route_length(Vector2(0.2, -4.4), Vector2(0.2, 95.6)), 0.0, 0.0001, "length is zero")
	service.free()


func test_two_lanes_per_direction_double_the_capacity() -> void:
	var one_a := _node(&"one_a", Vector2.ZERO)
	var one_b := _node(&"one_b", Vector2(100.0, 0.0))
	var one_road := _segment(&"seg_one", one_a, one_b, _street(1))
	var two_a := _node(&"two_a", Vector2(0.0, 50.0))
	var two_b := _node(&"two_b", Vector2(100.0, 50.0))
	var two_road := _segment(&"seg_two", two_a, two_b, _street(2))
	var lanes := LaneGraph.new()
	lanes.build(_nodes([one_a, one_b, two_a, two_b]), _segments([one_road, two_road]))

	var one_capacity := lanes.get_capacity(LaneGraph.edge_key(&"seg_one", LaneGraph.DIR_FORWARD))
	var two_capacity := lanes.get_capacity(LaneGraph.edge_key(&"seg_two", LaneGraph.DIR_FORWARD))
	check_almost(one_capacity, LaneGraph.capacity_for_lanes(1), 0.01, "one lane has one lane's capacity")
	check_almost(two_capacity, one_capacity * 2.0, 0.01, "two lanes have double the capacity")
	check_almost(LaneGraph.capacity_for_lanes(2), LaneGraph.capacity_for_lanes(1) * 2.0, 0.01, "the rule is exact")

	# The path profile carries no motor traffic and must not enter the lane graph.
	var path_a := _node(&"path_a", Vector2(200.0, 200.0))
	var path_b := _node(&"path_b", Vector2(240.0, 200.0))
	var walkway := _segment(&"seg_walk", path_a, path_b, _walkway())
	var with_path := LaneGraph.new()
	with_path.build(_nodes([one_a, one_b, path_a, path_b]), _segments([one_road, walkway]))
	check_false(with_path.has_edge(LaneGraph.edge_key(&"seg_walk", 1)), "a lane-less path has no lane edge")
	check_eq(with_path.get_edge_count(), 2, "only the street contributes directed edges")


func test_delay_rises_monotonically_with_volume_over_capacity() -> void:
	var a := _node(&"a", Vector2.ZERO)
	var b := _node(&"b", Vector2(100.0, 0.0))
	var road := _segment(&"seg_road", a, b, _street(1))
	var lanes := LaneGraph.new()
	lanes.build(_nodes([a, b]), _segments([road]))
	var sim := TrafficSim.new()
	sim.setup(lanes)

	var previous_speed := INF
	var previous_delay := -1.0
	var previous_commute := 2.0
	var first_speed := 0.0
	var last_speed := INF
	var first_delay := -1.0
	var last_delay := 0.0
	var service := _service(SidewalkGraph.new(), lanes, sim)
	for volume in [0.0, 450.0, 900.0, 1800.0, 2700.0]:
		sim.set_load(&"seg_road", volume)
		sim.settle()
		var speed := sim.get_edge_speed(&"seg_road")
		var delay := sim.get_intersection_delay(b.id)
		var commute := service.get_commute_index(Vector2(2.0, 0.0), Vector2(98.0, 0.0))
		check_true(speed <= previous_speed, "speed does not rise at %.0f vph" % volume)
		check_true(delay >= previous_delay, "junction delay does not fall at %.0f vph" % volume)
		check_true(commute <= previous_commute, "commute index does not improve at %.0f vph" % volume)
		if first_delay < 0.0:
			first_speed = speed
			first_delay = delay
		last_speed = speed
		last_delay = delay
		previous_speed = speed
		previous_delay = delay
		previous_commute = commute
	check_almost(first_speed, road.speed_limit_kph / 3.6, 0.01, "an empty road runs at its limit")
	check_almost(first_delay, 0.0, 0.0001, "an empty junction queues nothing")
	check_lt(last_speed, first_speed, "the loaded road is slower")
	check_lt(first_delay, last_delay, "the loaded junction queues")
	check_lt(sim.get_edge_speed_ratio(&"seg_road"), 0.9, "a saturated road is under 90 % of free flow")
	var adjacent := service.get_commute_index(Vector2(10.0, 0.0), Vector2(20.0, 0.0))
	check_lt(adjacent, 0.9, "adjacent addresses report the street's load, not a perfect 1.0")
	service.free()


func test_path_length_equals_the_sum_of_edge_lengths() -> void:
	var a := _node(&"a", Vector2.ZERO)
	var b := _node(&"b", Vector2(40.0, 0.0))
	var road := _segment(&"seg_road", a, b, _street(1))
	var graph := SidewalkGraph.new()
	graph.build(_nodes([a, b]), _segments([road]))

	var ids := graph.find_path_ids(Vector2(0.2, -4.4), Vector2(39.8, -4.4))
	check_true(ids.size() >= 2, "the walk has at least one edge")
	var edge_sum := 0.0
	var every_step_is_an_edge := true
	for i in range(1, ids.size()):
		var from_id := int(ids[i - 1])
		var to_id := int(ids[i])
		if not graph.are_connected(from_id, to_id):
			every_step_is_an_edge = false
		edge_sum += graph.get_node_position(from_id).distance_to(graph.get_node_position(to_id))
	var path := graph.find_path(Vector2(0.2, -4.4), Vector2(39.8, -4.4))
	var length := SidewalkGraph.polyline_length(path)
	check_true(every_step_is_an_edge, "every consecutive pair is a real graph edge")
	check_almost(edge_sum, length, 0.0001, "the path length is the sum of its edge lengths")
	check_almost(length, 40.0, 0.05, "a 40 m road is a 40 m walk")

	var service := _service(graph, LaneGraph.new(), TrafficSim.new())
	check_almost(service.get_route_length(Vector2(0.2, -4.4), Vector2(39.8, -4.4)), 40.0, 0.05, "the service agrees")
	service.free()


func test_rebuild_preserves_node_ids_for_unchanged_segments() -> void:
	var a := _node(&"a", Vector2.ZERO)
	var b := _node(&"b", Vector2(40.0, 0.0))
	var first := _segment(&"seg_first", a, b, _street(1))
	var graph := SidewalkGraph.new()
	graph.build(_nodes([a, b]), _segments([first]))
	var before := graph.get_segment_node_ids(&"seg_first")
	check_eq(before.size(), 22, "11 samples on each of two sidewalks")
	check_eq(graph.get_node_id_for_key("seg_first|L|0"), int(before[0]), "the key names its own node")
	check_eq(graph.get_key_for_node_id(int(before[0])), "seg_first|L|0", "and the id names its key")

	var c := _node(&"c", Vector2(0.0, 100.0))
	var d := _node(&"d", Vector2(40.0, 100.0))
	var other := _segment(&"seg_other", c, d, _street(1))
	graph.build(_nodes([a, b, c, d]), _segments([first, other]))
	var after := graph.get_segment_node_ids(&"seg_first")
	check_eq(after, before, "an unchanged segment keeps every sidewalk node id")
	check_eq(graph.get_node_id_for_key("seg_first|L|0"), int(before[0]), "the key still resolves")

	# Removing the other road must not disturb the first one either.
	graph.build(_nodes([a, b]), _segments([first]))
	check_eq(graph.get_segment_node_ids(&"seg_first"), before, "removing a neighbour keeps the ids")
	check_eq(graph.get_segment_node_ids(&"seg_other").size(), 0, "the removed segment is gone")


# --- graph shape and connectivity -------------------------------------------

func test_sidewalks_are_built_on_both_curbs() -> void:
	var a := _node(&"a", Vector2.ZERO)
	var b := _node(&"b", Vector2(40.0, 0.0))
	var road := _segment(&"seg_road", a, b, _street(1))
	var graph := SidewalkGraph.new()
	graph.build(_nodes([a, b]), _segments([road]))
	check_eq(graph.get_point_count(), 22, "two curb lines of 11 points")
	check_eq(graph.get_edge_count(), 20, "10 edges per curb; a dead end is not a crossing")
	var left := graph.get_node_position(graph.get_node_id_for_key("seg_road|L|0"))
	var right := graph.get_node_position(graph.get_node_id_for_key("seg_road|R|0"))
	check_almost(left.z, -4.4, 0.01, "left curb sits on the left band centre")
	check_almost(right.z, 4.4, 0.01, "right curb sits on the right band centre")
	check_almost(left.y, RoadProfile.CURB_RISE, 0.001, "walkers stand on the sidewalk surface")

	var walk_a := _node(&"walk_a", Vector2(0.0, 50.0))
	var walk_b := _node(&"walk_b", Vector2(40.0, 50.0))
	var walkway := _segment(&"seg_walk", walk_a, walk_b, _walkway())
	var path_graph := SidewalkGraph.new()
	path_graph.build(_nodes([walk_a, walk_b]), _segments([walkway]))
	check_eq(path_graph.get_point_count(), 11, "a lane-less path is one centreline")
	var centre := path_graph.get_node_position(path_graph.get_node_id_for_key("seg_walk|P|0"))
	check_almost(centre.z, 50.0, 0.01, "the path centreline has no lateral offset")


func test_a_junction_connects_curbs_and_crossings() -> void:
	var junction := _junction()
	var graph := SidewalkGraph.new()
	graph.build(junction["nodes"], junction["segments"])
	check_true(graph.has_graph(), "the junction produced a sidewalk graph")

	# Across the street at the junction: two curb points of the same segment.
	var cross := graph.find_path(Vector2(2.0, -4.4), Vector2(2.0, 4.4))
	check_true(cross.size() >= 2, "the two curbs are joined at the junction")
	check_lt(SidewalkGraph.polyline_length(cross), 12.0, "crossing beats walking to the end")

	# Around the corner: east road to north road.
	var corner := graph.find_path(Vector2(6.0, -4.4), Vector2(-4.4, -6.0))
	check_true(corner.size() >= 2, "two roads at a junction are connected")
	check_lt(SidewalkGraph.polyline_length(corner), 20.0, "the corner is a short walk")


## B1: the junction must connect on every built-in profile, not only on the narrow
## ones. The old join used a fixed 16 m radius: Avenue curbs are 17.6 m apart and
## Boulevard 28.6 m, so a 4-way of either had no sidewalk connection at all and every
## path across it was empty.
func test_every_builtin_profile_joins_at_a_four_way_junction() -> void:
	for profile in RoadProfileLibrary.builtin_profiles():
		var label := String(profile.profile_id)
		var fixture := _four_way(profile)
		var graph := SidewalkGraph.new()
		graph.build(fixture["nodes"], fixture["segments"])
		var walkable := _has_sidewalk(profile)
		check_eq(
			graph.has_graph(), walkable,
			"%s: a junction builds a sidewalk graph only where the profile has a walkable band" % label
		)
		if not walkable:
			continue
		var width := profile.get_total_width()
		if profile.is_path():
			# A lane-less ribbon is one centreline, so there is no "across"; the
			# corner join is still the rule under test.
			var west_centre := graph.get_node_id_for_key("seg_j_west|P|0")
			var north_centre := graph.get_node_id_for_key("seg_j_north|P|0")
			check_true(west_centre > 0, "%s: the west arm has a centreline end" % label)
			check_true(graph.are_connected(west_centre, north_centre), "%s: two arms join at the node" % label)
			continue
		var left := graph.get_node_id_for_key("seg_j_west|L|0")
		var right := graph.get_node_id_for_key("seg_j_west|R|0")
		check_true(left > 0 and right > 0, "%s: the west arm has both curb ends" % label)
		check_true(graph.are_connected(left, right), "%s: the two curbs join at a 4-way (the crossing)" % label)
		var across := graph.find_path(_xz(graph.get_node_position(left)), _xz(graph.get_node_position(right)))
		check_true(across.size() >= 2, "%s: a path across the junction exists" % label)
		var gap := width - profile.sidewalk_l * 0.5 - profile.sidewalk_r * 0.5
		check_almost(
			SidewalkGraph.polyline_length(across), gap, 0.05,
			"%s: the crossing is the width between the curb centres" % label
		)

		var east_left := graph.get_node_id_for_key("seg_j_east|L|0")
		var north_left := graph.get_node_id_for_key("seg_j_north|L|0")
		check_true(graph.are_connected(east_left, north_left), "%s: two arms join around the corner" % label)
		var corner := graph.find_path(_xz(graph.get_node_position(east_left)), _xz(graph.get_node_position(north_left)))
		check_true(corner.size() >= 2, "%s: a path around the corner exists" % label)
		check_lt(
			SidewalkGraph.polyline_length(corner), width + 0.5,
			"%s: the corner is one short hop, not a detour" % label
		)

		# A mid-span split is degree 2: a curb continues on its own side, and the
		# asphalt is not crossed there. 8 m segments put the shared node at index 2.
		var split := _split(profile)
		var split_graph := SidewalkGraph.new()
		split_graph.build(split["nodes"], split["segments"])
		var left_end := split_graph.get_node_id_for_key("seg_s_a|L|2")
		var left_start := split_graph.get_node_id_for_key("seg_s_b|L|0")
		var right_start := split_graph.get_node_id_for_key("seg_s_b|R|0")
		check_true(split_graph.are_connected(left_end, left_start), "%s: the curb continues through a split" % label)
		check_false(split_graph.are_connected(left_end, right_start), "%s: a mid-span split is not a crossing" % label)


func test_lane_graph_forbids_u_turns_at_a_three_way() -> void:
	var junction := _junction()
	var lanes := LaneGraph.new()
	lanes.build(junction["nodes"], junction["segments"])
	check_eq(lanes.get_edge_count(), 6, "three two-way roads make six directed edges")
	check_true(lanes.is_junction(&"n_center"), "the centre counts as a junction")

	var into_center := LaneGraph.edge_key(&"seg_east", LaneGraph.DIR_BACKWARD)
	var out_west := LaneGraph.edge_key(&"seg_west", LaneGraph.DIR_FORWARD)
	var u_turn := LaneGraph.edge_key(&"seg_east", LaneGraph.DIR_FORWARD)
	check_false(lanes.is_u_turn_allowed(into_center, u_turn), "no U-turn at a 3-way")
	check_true(lanes.is_u_turn_allowed(into_center, out_west), "a normal turn stays legal")

	var route := lanes.find_route(&"n_east", &"n_north")
	check_true(route.size() >= 2, "east to north routes through the centre")
	check_eq(route[0], into_center, "the route arrives on the east road")
	check_eq(route[route.size() - 1], LaneGraph.edge_key(&"seg_north", 1), "and leaves on the north road")
	var legal := true
	for i in range(1, route.size()):
		if not lanes.is_u_turn_allowed(route[i - 1], route[i]):
			legal = false
	check_true(legal, "the route never U-turns")
	check_eq(lanes.find_route(&"n_east", &"n_east").size(), 0, "a node to itself is not a route")

	# A dead end must keep the U-turn legal, or the car could never leave.
	var dead_a := _node(&"dead_a", Vector2(200.0, 0.0))
	var dead_b := _node(&"dead_b", Vector2(240.0, 0.0))
	var dead_road := _segment(&"seg_dead", dead_a, dead_b, _street(1))
	var dead_lanes := LaneGraph.new()
	dead_lanes.build(_nodes([dead_a, dead_b]), _segments([dead_road]))
	check_true(
		dead_lanes.is_u_turn_allowed(
			LaneGraph.edge_key(&"seg_dead", LaneGraph.DIR_BACKWARD),
			LaneGraph.edge_key(&"seg_dead", LaneGraph.DIR_FORWARD)
		),
		"a dead end allows the U-turn"
	)


func test_profile_groups_are_exposed() -> void:
	var a := _node(&"a", Vector2.ZERO)
	var b := _node(&"b", Vector2(40.0, 0.0))
	var road := _segment(&"seg_road", a, b, _street(1))
	var lanes := LaneGraph.new()
	lanes.build(_nodes([a, b]), _segments([road]))
	check_eq(lanes.get_edges_for_profile(&"street_test").size(), 2, "both directions share the profile group")
	check_eq(lanes.get_edges_for_profile(&"missing").size(), 0, "an unknown profile is an empty group")


## B3: a route for a profile only uses that profile's edges. Two connections between
## the same nodes: a direct Street and a longer Boulevard. The unfiltered route takes
## the street, the profile route must stay on the boulevard, and a profile trip must
## load the boulevard only.
func test_a_route_and_a_trip_respect_a_profile() -> void:
	var a := _node(&"p_a", Vector2.ZERO)
	var b := _node(&"p_b", Vector2(100.0, 0.0))
	var c := _node(&"p_c", Vector2(0.0, -60.0))
	var street := _segment(&"seg_direct", a, b, _street(1))
	var boulevard := _boulevard()
	var first_half := _segment(&"seg_blvd_a", a, c, boulevard)
	var second_half := _segment(&"seg_blvd_b", c, b, boulevard)
	var lanes := LaneGraph.new()
	lanes.build(_nodes([a, b, c]), _segments([street, first_half, second_half]))

	var open_route := lanes.find_route(a.id, b.id)
	check_eq(open_route.size(), 1, "the unfiltered route takes the direct street")
	if open_route.size() == 1:
		check_eq(
			StringName(lanes.get_edge(open_route[0])["profile_id"]), &"street_test",
			"and that edge is the street"
		)

	var boulevard_route := lanes.find_route(a.id, b.id, &"boulevard_test")
	check_eq(boulevard_route.size(), 2, "the boulevard route takes the detour")
	var stays_on_profile := true
	for key in boulevard_route:
		if StringName(lanes.get_edge(key)["profile_id"]) != &"boulevard_test":
			stays_on_profile = false
	check_true(stays_on_profile, "a profile route never uses another profile's edge")
	check_eq(lanes.find_route(a.id, b.id, &"missing").size(), 0, "a profile with no edge has no route")

	var sim := TrafficSim.new()
	sim.setup(lanes)
	check_true(sim.add_trip(a.id, b.id, 900.0, &"boulevard_test"), "a profile trip is assigned")
	sim.settle()
	check_almost(sim.get_volume(&"seg_direct", 1), 0.0, 0.01, "the street carries none of it")
	check_almost(sim.get_volume(&"seg_blvd_a", 1), 900.0, 0.01, "the first boulevard half carries it")
	check_almost(sim.get_volume(&"seg_blvd_b", 1), 900.0, 0.01, "and the second half too")
	check_true(sim.add_trip(a.id, b.id, 100.0), "an unfiltered trip still routes")


# --- traffic model ----------------------------------------------------------

func test_traffic_steps_at_ten_hertz_and_relaxes_toward_its_target() -> void:
	var a := _node(&"a", Vector2.ZERO)
	var b := _node(&"b", Vector2(100.0, 0.0))
	var road := _segment(&"seg_road", a, b, _street(1))
	var lanes := LaneGraph.new()
	lanes.build(_nodes([a, b]), _segments([road]))
	var sim := TrafficSim.new()
	sim.setup(lanes)

	check_almost(sim.get_edge_speed(&"seg_road"), road.speed_limit_kph / 3.6, 0.01, "an empty road runs free")
	check_true(sim.add_trip(a.id, b.id, 900.0), "a legal trip is assigned")
	check_almost(sim.get_volume(&"seg_road", 1), 0.0, 0.01, "demand is a target until a step runs")
	sim.settle()
	check_almost(sim.get_volume(&"seg_road", 1), 900.0, 0.01, "settle puts the volume on the edge")
	check_almost(sim.get_volume(&"seg_road", -1), 0.0, 0.01, "the other direction stays empty")

	sim.clear_load()
	var before := sim.get_edge_speed(&"seg_road")
	check_almost(before, road.speed_limit_kph / 3.6, 0.01, "clearing the load restores free flow")
	check_true(sim.add_trip(a.id, b.id, 900.0), "the trip is re-assigned")
	sim.advance_tick()
	check_eq(sim.get_tick_count(), 1, "one 20 Hz tick is half a step")
	check_almost(sim.get_edge_speed(&"seg_road"), before, 0.0001, "nothing changed on the odd tick")
	sim.advance_tick()
	check_eq(sim.get_tick_count(), 2, "two ticks are one 10 Hz step")
	check_lt(sim.get_edge_speed(&"seg_road"), before, "the load reaches the edge on the even tick")
	sim.settle()
	check_almost(sim.get_volume(&"seg_road", 1), 900.0, 0.01, "settle is exact")
	check_true(sim.is_ready(), "a road graph makes the simulator ready")


func test_routed_demand_survives_a_rebuild_without_doubling() -> void:
	var a := _node(&"a", Vector2.ZERO)
	var b := _node(&"b", Vector2(100.0, 0.0))
	var road := _segment(&"seg_road", a, b, _street(1))
	var lanes := LaneGraph.new()
	lanes.build(_nodes([a, b]), _segments([road]))
	var sim := TrafficSim.new()
	sim.setup(lanes)
	check_true(sim.add_trip(a.id, b.id, 900.0), "the trip is assigned")
	sim.settle()
	check_almost(sim.get_volume(&"seg_road", 1), 900.0, 0.01, "the trip loads the road once")

	var c := _node(&"c", Vector2(0.0, 100.0))
	var d := _node(&"d", Vector2(100.0, 100.0))
	var other := _segment(&"seg_other", c, d, _street(1))
	lanes.build(_nodes([a, b, c, d]), _segments([road, other]))
	sim.setup(lanes)
	sim.settle()
	check_almost(sim.get_volume(&"seg_road", 1), 900.0, 0.01, "a rebuild does not double routed demand")
	sim.setup(lanes)
	sim.settle()
	check_almost(sim.get_volume(&"seg_road", 1), 900.0, 0.01, "a second rebuild does not either")

	sim.set_load(&"seg_road", 450.0)
	sim.setup(lanes)
	sim.settle()
	check_almost(sim.get_volume(&"seg_road", 1), 1350.0, 0.01, "manual load and the trip add once each")


func test_traffic_is_empty_and_null_safe_without_a_lane_graph() -> void:
	var sim := TrafficSim.new()
	check_false(sim.is_ready(), "no lane graph means not ready")
	check_almost(sim.get_edge_speed(&"seg_road"), 0.0, 0.0001, "speed degrades to zero")
	check_almost(sim.get_intersection_delay(&"n_a"), 0.0, 0.0001, "delay degrades to zero")
	check_almost(sim.get_average_saturation(), 0.0, 0.0001, "saturation degrades to zero")
	sim.advance_tick()
	sim.settle()
	check_eq(sim.get_trip_count(), 0, "nothing to route")
	check_false(sim.add_trip(&"a", &"b", 100.0), "a trip without a graph is refused, not an error")


func test_service_is_null_safe_before_the_road_lane_lands() -> void:
	var service := MobilityService.new()
	check_false(service.is_ready(), "a bare service is not ready")
	check_eq(service.get_sidewalk_path(Vector2.ZERO, Vector2(10.0, 10.0)).size(), 0, "no path")
	check_almost(service.get_route_length(Vector2.ZERO, Vector2(10.0, 10.0)), 0.0, 0.0001, "no length")
	check_almost(service.get_edge_speed(&"seg"), 0.0, 0.0001, "no speed")
	check_almost(service.get_intersection_delay(&"n"), 0.0, 0.0001, "no delay")
	check_almost(service.get_commute_index(Vector2.ZERO, Vector2(10.0, 10.0)), 0.0, 0.0001, "no index")
	service.free()

	# B6/B7: a hand-built setup can hold any subset of the three graphs.
	var no_traffic := _service(SidewalkGraph.new(), LaneGraph.new(), null)
	check_false(no_traffic.is_ready(), "a service without traffic is not ready")
	check_almost(
		no_traffic._local_speed_index(&"n_center"), 0.0, 0.0001,
		"the local index survives a missing traffic model"
	)
	no_traffic.free()
	var no_lanes := _service(SidewalkGraph.new(), null, TrafficSim.new())
	check_false(no_lanes.is_ready(), "a service without a lane graph is not ready")
	check_almost(
		no_lanes.get_commute_index(Vector2.ZERO, Vector2(10.0, 10.0)), 0.0, 0.0001,
		"and answers no commute index"
	)
	check_almost(
		no_lanes._local_speed_index(&"n_center"), 0.0, 0.0001,
		"the local index survives a missing lane graph"
	)
	no_lanes.free()


# --- overlay and root -------------------------------------------------------

func test_traffic_overlay_paints_road_cells_only() -> void:
	var a := _node(&"a", Vector2(-60.0, 0.0))
	var b := _node(&"b", Vector2(60.0, 0.0))
	var road := _segment(&"seg_road", a, b, _street(1))
	var lanes := LaneGraph.new()
	lanes.build(_nodes([a, b]), _segments([road]))
	var sim := TrafficSim.new()
	sim.setup(lanes)

	var overlay := TrafficOverlayProvider.new()
	overlay.setup(sim, _segments([road]))
	var free_image := overlay.build_image()
	check_true(free_image != null, "the image builds")
	var free_pixel := free_image.get_pixel(50, 50)
	check_true(free_pixel.g > free_pixel.r, "an empty road is green")
	check_almost(free_image.get_pixel(5, 5).a, 0.0, 0.001, "a cell with no road stays transparent")

	sim.set_load(&"seg_road", 3600.0)
	sim.settle()
	overlay.setup(sim, _segments([road]))
	var texture := overlay.get_heatmap()
	check_true(texture != null, "a road gives the overlay a heatmap")
	check_eq(texture.get_width(), 100, "heatmap width is the district in 4 m cells")
	check_eq(texture.get_height(), 100, "heatmap height is the district in 4 m cells")
	check_eq(overlay.get_overlay_group(), &"info", "traffic is an info overlay")
	check_eq(overlay.get_overlay_label(), "Traffic", "the legend has a name")
	var loaded_pixel := overlay.build_image().get_pixel(50, 50)
	check_true(loaded_pixel.a > 0.0, "a road cell is painted")
	check_true(loaded_pixel.r > loaded_pixel.g, "a congested road is red")
	check_true(overlay.get_heatmap() == texture, "the heatmap is cached between polls")

	var empty := TrafficOverlayProvider.new()
	check_true(empty.get_heatmap() == null, "no roads means no data, not an error")

	var walk_a := _node(&"walk_only_a", Vector2(-50.0, 60.0))
	var walk_b := _node(&"walk_only_b", Vector2(50.0, 60.0))
	var walk_segment := _segment(&"seg_walk_only", walk_a, walk_b, _walkway())
	var walk_lanes := LaneGraph.new()
	walk_lanes.build(_nodes([walk_a, walk_b]), _segments([walk_segment]))
	var walk_sim := TrafficSim.new()
	walk_sim.setup(walk_lanes)
	var path_overlay := TrafficOverlayProvider.new()
	path_overlay.setup(walk_sim, _segments([walk_segment]))
	check_true(path_overlay.get_heatmap() == null, "a path-only network has no traffic data")


func test_mobility_root_registers_and_unregisters_the_service() -> void:
	# B8: a second root (or a Main another test file left in the tree) would replace
	# the live registration, and this instance's teardown would then remove it. Assert
	# the slot is free first, and give the tree back the way the test found it.
	if ServiceLocator.get_service(&"mobility") != null:
		check_true(false, "no other root holds &\"mobility\" before this test registers one")
		return
	# B4: lane M registers the same overlay id today (CR-032). Mobility must win
	# whatever ran first, so the earlier provider is planted deliberately, and the
	# one the test found must come back when the test is done.
	var previous_overlay: Object = OverlayService.get_provider(TrafficOverlayProvider.OVERLAY_ID)
	var earlier_overlay := FakeOverlay.new()
	OverlayService.register_provider(TrafficOverlayProvider.OVERLAY_ID, earlier_overlay)

	var packed := load(ROOT_SCENE) as PackedScene
	check_true(packed != null, "MobilityRoot.tscn loads")
	if packed == null:
		OverlayService.unregister_provider(TrafficOverlayProvider.OVERLAY_ID)
		return
	var instance := packed.instantiate() as MobilityRoot
	check_true(instance != null, "MobilityRoot instantiates")
	if instance == null:
		OverlayService.unregister_provider(TrafficOverlayProvider.OVERLAY_ID)
		return
	var root := get_tree_root()
	check_true(root != null, "the scene tree root exists")
	if root == null:
		instance.free()
		OverlayService.unregister_provider(TrafficOverlayProvider.OVERLAY_ID)
		return
	root.add_child(instance)
	check_true(ServiceLocator.get_service(&"mobility") == instance.get_service(), "registered as &\"mobility\"")
	check_true(
		OverlayService.get_provider(TrafficOverlayProvider.OVERLAY_ID) == instance.get_overlay(),
		"mobility takes the traffic overlay id from an earlier provider"
	)
	check_eq(instance.get_service().get_sidewalk_path(Vector2.ZERO, Vector2(10.0, 10.0)).size(), 0, "no roads, no path")
	check_almost(instance.get_service().get_commute_index(Vector2.ZERO, Vector2(10.0, 10.0)), 0.0, 0.0001, "no roads, no index")
	check_true(instance.get_last_rebuild_usec() >= 0, "the rebuild was measured")
	instance.rebuild_now()
	check_almost(instance.get_service().get_last_rebuild_usec(), float(instance.get_last_rebuild_usec()), 1.0, "the service reports the rebuild cost")
	instance.free()
	check_true(ServiceLocator.get_service(&"mobility") == null, "unregisters with the root")
	check_true(
		OverlayService.get_provider(TrafficOverlayProvider.OVERLAY_ID) == earlier_overlay,
		"the displaced overlay is handed back on teardown"
	)
	OverlayService.unregister_provider(TrafficOverlayProvider.OVERLAY_ID)
	if previous_overlay != null:
		OverlayService.register_provider(TrafficOverlayProvider.OVERLAY_ID, previous_overlay)


func test_congestion_is_published_to_metrics_when_the_service_answers() -> void:
	if ServiceLocator.get_service(&"mobility") != null:
		check_true(false, "no other root holds &\"mobility\" before this test registers one")
		return
	var fake := FakeMetrics.new()
	var previous_service: Object = ServiceLocator.get_service(&"metrics")
	ServiceLocator.register(&"metrics", fake)
	var network := RoadNetwork.new()
	var profile := _street(1)
	var from_node := network.add_node(Vector3.ZERO)
	var to_node := network.add_node(Vector3(60.0, 0.0, 0.0))
	var segment := network.add_segment(from_node.id, to_node.id, profile)
	# A lane-less ribbon must never reach the congestion feed (B5).
	var path_from := network.add_node(Vector3(0.0, 0.0, 60.0))
	var path_to := network.add_node(Vector3(60.0, 0.0, 60.0))
	var walkway := network.add_segment(path_from.id, path_to.id, _walkway())
	var previous_network := RoadService.get_network()
	RoadService.set_network(network)

	var packed := load(ROOT_SCENE) as PackedScene
	var instance := packed.instantiate() as MobilityRoot
	var tree := get_tree_root()
	if tree == null or instance == null:
		check_true(false, "the scene tree and root are available")
		RoadService.set_network(previous_network)
		network.free()
		fake.free()
		return
	tree.add_child(instance)
	check_eq(fake.calls.size(), 1, "one congestion sample per drivable segment on a rebuild")
	var published_walkway := false
	for call in fake.calls:
		if StringName(call["segment"]) == walkway.id:
			published_walkway = true
	check_false(published_walkway, "a lane-less path is not published to metrics")
	if fake.calls.size() > 0:
		check_eq(StringName(fake.calls[0]["segment"]), segment.id, "the sample names the segment")
		check_almost(float(fake.calls[0]["saturation"]), 0.0, 0.0001, "an empty road sits at zero")

	instance.get_traffic().set_load(segment.id, 3600.0)
	instance.rebuild_now()
	var last: Dictionary = fake.calls[fake.calls.size() - 1]
	check_true(float(last["saturation"]) > 1.0, "load reaches the metrics feed through the locator")

	instance.free()
	RoadService.set_network(previous_network)
	network.free()
	if previous_service != null:
		ServiceLocator.register(&"metrics", previous_service)
	else:
		ServiceLocator.unregister(&"metrics")
	fake.free()


## The wave's ceiling for one whole rebuild (sidewalks + lanes + traffic), the frame
## the wave budgeted against.
const FRAME_BUDGET_USEC := 16_000
## A wall-clock gate on a shared machine needs a margin, so the assertion allows
## CI_MARGIN times the budget (32 ms). Measured after FU4 on the reference machine
## (headless, 4.8-beta3, RX 9060 XT): about 3 ms for this 60-segment fixture, so a
## healthy run is ~10x under the assertion. The bare budget still emits a warning, so
## a run that misses the frame but passes the gate is visible in the log.
const CI_MARGIN := 2


## FU4 item 2: this test used to warn and pass. The rebuild now fits the budget, so it
## asserts it. The timing is the median of three runs after one warm-up pass: the first
## pass bakes each segment's Curve3D, which the road lane does when the road is authored,
## so a cold first pass is a load-time cost, not a rebuild a frame has to pay.
func test_a_connected_sixty_segment_grid_rebuilds_inside_the_frame_budget() -> void:
	var nodes: Array[RoadNode] = []
	var segments: Array[RoadSegment] = []
	var grid := _grid(6, 6, 40.0)
	nodes.assign(grid["nodes"])
	segments.assign(grid["segments"])
	var graph := SidewalkGraph.new()
	var lanes := LaneGraph.new()
	var sim := TrafficSim.new()
	graph.build(nodes, segments)
	lanes.build(nodes, segments)
	sim.setup(lanes)
	var timings: Array[int] = []
	for run in 3:
		var started := Time.get_ticks_usec()
		graph.build(nodes, segments)
		lanes.build(nodes, segments)
		sim.setup(lanes)
		timings.append(Time.get_ticks_usec() - started)
	timings.sort()
	var elapsed := timings[1]
	check_eq(segments.size(), 60, "a 5 x 5 cell grid is 60 roads")
	check_true(graph.get_point_count() >= 1000, "the grid produced a real sidewalk graph")
	check_eq(lanes.get_edge_count(), 120, "60 two-way roads")
	if elapsed > FRAME_BUDGET_USEC:
		push_warning(
			"PERF mobility rebuild %d us > %d us (60 connected segments, median of 3)"
			% [elapsed, FRAME_BUDGET_USEC]
		)
	check_true(
		elapsed <= FRAME_BUDGET_USEC * CI_MARGIN,
		(
			"a 60-segment rebuild takes %d us, inside the %d us frame budget times the %dx CI margin"
			% [elapsed, FRAME_BUDGET_USEC, CI_MARGIN]
		)
	)


## FU4: the build was rewritten for cost (packed per-curb id arrays, one curve sample
## per cross-section instead of one per curb, no per-point key String, a prune that
## walks curb lines instead of points). None of that may change what the graph is: the
## same points with the same ids in the same order, the same number of edges, and the
## same route for every pair. The pre-FU4 build from HEAD was compared against this one
## on nine fixtures (1,312 checks, 0 differences); this test keeps it under the gate.
func test_a_rebuild_keeps_the_points_the_edges_and_the_routes() -> void:
	var junction := _junction()
	var graph := SidewalkGraph.new()
	graph.build(junction["nodes"], junction["segments"])
	var before_ids := graph.get_node_ids()
	var before_edges := graph.get_edge_count()
	var before_routes := _route_keys(graph, junction["segments"])
	check_true(before_edges > 0, "the junction has sidewalk edges")

	graph.build(junction["nodes"], junction["segments"])
	check_eq(graph.get_node_ids(), before_ids, "a rebuild keeps every point id, in the same order")
	check_eq(graph.get_edge_count(), before_edges, "and the same number of edges")
	check_eq(_route_keys(graph, junction["segments"]), before_routes, "and the same route for every pair")

	# A curb line that grows keeps the ids it had, and the new samples are new ids.
	var longer_a := _node(&"n_long_a", Vector2(0.0, 300.0))
	var longer_b := _node(&"n_long_b", Vector2(80.0, 300.0))
	var road := _segment(&"seg_long", longer_a, longer_b, _street(1))
	graph.build(_nodes([longer_a, longer_b]), _segments([road]))
	var grown := graph.get_segment_node_ids(&"seg_long")
	check_eq(grown.size(), 42, "an 80 m road is 21 samples on each curb")
	check_eq(graph.get_key_for_node_id(int(grown[0])), "seg_long|L|0", "the first sample names its key")
	var longer_c := _node(&"n_long_c", Vector2(40.0, 300.0))
	var shorter := _segment(&"seg_long", longer_a, longer_c, _street(1))
	graph.build(_nodes([longer_a, longer_c]), _segments([shorter]))
	check_eq(
		graph.get_segment_node_ids(&"seg_long").size(), 22,
		"a shortened road drops the samples it no longer has"
	)
	check_eq(
		graph.get_node_id_for_key("seg_long|L|0"), int(grown[0]),
		"and keeps the id of the samples that remain"
	)


## FU4: reverse_key() reads the link the lane-graph build computed instead of
## formatting "<segment>|<-direction>" for every neighbour of every A* pop (that
## formatting was most of an 11 ms re-route). Both forms must answer the same key, or
## the U-turn rule changes.
func test_every_reverse_key_matches_the_formatted_key() -> void:
	var grid := _grid(6, 6, 40.0)
	var lanes := LaneGraph.new()
	lanes.build(grid["nodes"], grid["segments"])
	var checked := 0
	for key in lanes.get_edge_keys():
		var edge := lanes.get_edge(key)
		var expected := LaneGraph.edge_key(StringName(edge["segment_id"]), -int(edge["direction"]))
		check_eq(lanes.reverse_key(key), expected, "reverse of %s" % key)
		checked += 1
	check_eq(checked, 120, "every directed edge was checked")
	check_eq(lanes.reverse_key(&"seg_missing|1"), &"", "an unknown edge has no reverse")


## FU4: find_route() now searches packed index tables built beside the dictionaries.
## The rebuild that fills them must not change a route, and must not lose the U-turn
## rule at a junction.
func test_a_lane_route_survives_a_rebuild() -> void:
	var junction := _junction()
	var lanes := LaneGraph.new()
	lanes.build(junction["nodes"], junction["segments"])
	var before := lanes.find_route(&"n_east", &"n_north")
	check_true(before.size() >= 2, "east to north routes through the centre")
	lanes.build(junction["nodes"], junction["segments"])
	check_eq(lanes.find_route(&"n_east", &"n_north"), before, "a rebuild answers the same route")
	check_eq(lanes.find_route(&"n_east", &"n_east").size(), 0, "a node to itself is still no route")
	check_eq(lanes.find_route(&"n_east", &"n_nowhere").size(), 0, "an unknown node is still no route")


## B2: the routed rebuild is the acceptance case, not the empty one. 264 segments
## with 20 routed trips took 91-93 ms of routing before the heap/A* (one O(E^2)
## Dijkstra per trip), against a 16 ms budget. This times the whole
## MobilityRoot._rebuild() path, so the number is the real one and the breakdown
## names the remaining cost. Wall-clock is machine-dependent: warn, never fail
## (skills/08 §7); the wave report records the measured numbers.
func test_a_twelve_by_twelve_grid_with_twenty_trips_measures_the_rebuild() -> void:
	var nodes: Array[RoadNode] = []
	var segments: Array[RoadSegment] = []
	var grid := _grid(12, 12, 40.0)
	nodes.assign(grid["nodes"])
	segments.assign(grid["segments"])
	var lanes := LaneGraph.new()
	var sim := TrafficSim.new()
	lanes.build(nodes, segments)
	sim.setup(lanes)
	var assigned := 0
	for i in 20:
		var from_index := (i * 37) % nodes.size()
		var to_index := (i * 53 + 11) % nodes.size()
		if from_index == to_index:
			to_index = (to_index + 1) % nodes.size()
		if sim.add_trip(nodes[from_index].id, nodes[to_index].id, 600.0):
			assigned += 1
	check_eq(segments.size(), 264, "a 12 x 12 grid is 264 roads")
	check_eq(lanes.get_edge_count(), 528, "264 two-way roads")
	check_eq(assigned, 20, "every trip found a route")
	check_eq(sim.get_trip_count(), 20, "all twenty trips are kept")
	sim.settle()
	check_true(sim.get_average_saturation() > 0.0, "the routed demand reaches the edges")

	# The rebuild path MobilityRoot takes, in its order: sidewalks, lanes, then the
	# traffic model, which re-routes every trip because the graph changed.
	var sidewalk := SidewalkGraph.new()
	var started := Time.get_ticks_usec()
	sidewalk.build(nodes, segments)
	var sidewalk_usec := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	lanes.build(nodes, segments)
	var lanes_usec := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	sim.setup(lanes)
	var traffic_usec := Time.get_ticks_usec() - started
	var elapsed := sidewalk_usec + lanes_usec + traffic_usec
	check_eq(sidewalk.get_point_count(), 5808, "264 roads put 22 samples on each of two curbs")
	# A duplicate A* edge would raise this count: the join adds one edge per curb pair
	# and the _connect() guard that used to filter duplicates is gone (FU4).
	check_eq(sidewalk.get_edge_count(), 8688, "5,280 curb steps plus 3,408 junction joins, no duplicates")
	check_eq(sim.get_trip_count(), 20, "the rebuild keeps every routed trip")
	check_true(sim.get_average_saturation() > 0.0, "routed demand survives the rebuild")
	if elapsed > 16000:
		push_warning(
			(
				"PERF mobility rebuild %d us > 16000 us (264 segments, 20 trips; "
				+ "sidewalk %d, lanes %d, traffic %d)"
			)
			% [elapsed, sidewalk_usec, lanes_usec, traffic_usec]
		)


# --- fixtures ---------------------------------------------------------------

func _street(lanes_fwd: int, lanes_back: int = 1) -> RoadProfile:
	var profile := RoadProfile.new()
	profile.profile_id = &"street_test"
	profile.display_name = "Test Street"
	profile.kind = RoadProfile.Kind.STREET
	profile.lane_fwd = lanes_fwd
	profile.lane_back = lanes_back
	profile.lane_width = 3.4
	profile.sidewalk_l = 2.0
	profile.sidewalk_r = 2.0
	profile.parking_l = RoadProfile.Parking.NONE
	profile.parking_r = RoadProfile.Parking.NONE
	profile.median_type = RoadProfile.Median.NONE
	profile.median_width = 0.0
	profile.sanitise()
	return profile


func _walkway() -> RoadProfile:
	var profile := RoadProfile.new()
	profile.profile_id = &"walk_test"
	profile.display_name = "Test Path"
	profile.kind = RoadProfile.Kind.WALKWAY
	profile.sidewalk_l = 1.6
	profile.sidewalk_r = 1.6
	profile.sanitise()
	return profile


## A wide three-lane road, used to prove that a route can be kept on one profile.
func _boulevard() -> RoadProfile:
	var profile := RoadProfile.new()
	profile.profile_id = &"boulevard_test"
	profile.display_name = "Test Boulevard"
	profile.kind = RoadProfile.Kind.STREET
	profile.lane_fwd = 3
	profile.lane_back = 3
	profile.lane_width = 3.6
	profile.sidewalk_l = 4.0
	profile.sidewalk_r = 4.0
	profile.parking_l = RoadProfile.Parking.NONE
	profile.parking_r = RoadProfile.Parking.NONE
	profile.median_type = RoadProfile.Median.PLANTED
	profile.median_width = 3.0
	profile.sanitise()
	return profile


## Plan position of a world point: SidewalkGraph queries speak Vector2(x, z).
func _xz(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


## The left curb's midpoint of a segment, as a plan position. It is an exact graph
## sample on every fixture here, so a query snaps to it with no tie to break.
func _curb_mid(segment: RoadSegment) -> Vector2:
	var sample := segment.sample_transform(segment.get_length() * 0.5)
	var tangent := (-sample.basis.z).normalized()
	var right := tangent.cross(Vector3.UP).normalized()
	var world := sample.origin + right * -4.4
	return Vector2(world.x, world.z)


## Every ordered pair's route as node keys, so a rebuild's routes can be compared to
## the previous build's without depending on integer id allocation.
func _route_keys(graph: SidewalkGraph, segments: Array[RoadSegment]) -> String:
	var parts := PackedStringArray()
	for i in segments.size():
		for j in segments.size():
			if i == j:
				continue
			var keys := PackedStringArray()
			for raw_id in graph.find_path_ids(_curb_mid(segments[i]), _curb_mid(segments[j])):
				keys.append(graph.get_key_for_node_id(int(raw_id)))
			parts.append("%s>%s=%s" % [String(segments[i].id), String(segments[j].id), ">".join(keys)])
	return "\n".join(parts)


## A profile has a walkable band when the graph will build one for it.
func _has_sidewalk(profile: RoadProfile) -> bool:
	if profile.is_path():
		return profile.get_total_width() > 0.1
	return maxf(profile.sidewalk_l, profile.sidewalk_r) > SidewalkGraph.MIN_SIDEWALK_M


func _node(node_id: StringName, xz: Vector2) -> RoadNode:
	var node := RoadNode.new()
	node.id = node_id
	node.position = Vector3(xz.x, 0.0, xz.y)
	return node


func _segment(
	segment_id: StringName, from_node: RoadNode, to_node: RoadNode, profile: RoadProfile
) -> RoadSegment:
	var segment := RoadSegment.new()
	segment.id = segment_id
	segment.start_node_id = from_node.id
	segment.end_node_id = to_node.id
	segment.profile = profile
	segment.speed_limit_kph = 50.0
	segment.control_points = PackedVector3Array([from_node.position, to_node.position])
	from_node.add_segment(segment.id)
	to_node.add_segment(segment.id)
	return segment


func _nodes(values: Array) -> Array[RoadNode]:
	var out: Array[RoadNode] = []
	for value in values:
		out.append(value)
	return out


func _segments(values: Array) -> Array[RoadSegment]:
	var out: Array[RoadSegment] = []
	for value in values:
		out.append(value)
	return out


## A square lattice of two-way test streets: `rows` x `columns` nodes, `spacing`
## metres apart, each joined to its east and its south neighbour.
func _grid(rows: int, columns: int, spacing: float) -> Dictionary:
	var nodes: Array[RoadNode] = []
	var by_cell: Dictionary = {}
	for row in rows:
		for column in columns:
			var node := _node(
				StringName("g_%d_%d" % [row, column]),
				Vector2(-100.0 + column * spacing, -100.0 + row * spacing)
			)
			by_cell[Vector2i(column, row)] = node
			nodes.append(node)
	var segments: Array[RoadSegment] = []
	for row in rows:
		for column in columns:
			if column < columns - 1:
				segments.append(_segment(
					StringName("seg_h_%d_%d" % [row, column]),
					by_cell[Vector2i(column, row)],
					by_cell[Vector2i(column + 1, row)],
					_street(1)
				))
			if row < rows - 1:
				segments.append(_segment(
					StringName("seg_v_%d_%d" % [row, column]),
					by_cell[Vector2i(column, row)],
					by_cell[Vector2i(column, row + 1)],
					_street(1)
				))
	return {"nodes": nodes, "segments": segments}


## A 3-way: three two-way streets meeting at n_center.
func _junction() -> Dictionary:
	var center := _node(&"n_center", Vector2.ZERO)
	var east := _node(&"n_east", Vector2(40.0, 0.0))
	var north := _node(&"n_north", Vector2(0.0, -40.0))
	var west := _node(&"n_west", Vector2(-40.0, 0.0))
	var profile := _street(1)
	var east_road := _segment(&"seg_east", center, east, profile)
	var north_road := _segment(&"seg_north", center, north, profile)
	var west_road := _segment(&"seg_west", center, west, profile)
	return {
		"nodes": _nodes([center, east, north, west]),
		"segments": _segments([east_road, north_road, west_road]),
	}


func _service(sidewalk: SidewalkGraph, lanes: LaneGraph, sim: TrafficSim) -> MobilityService:
	var service := MobilityService.new()
	service.setup(sidewalk, lanes, sim)
	return service


## Two 8 m segments meeting at a degree-2 node: a mid-span split, not a junction.
func _split(profile: RoadProfile) -> Dictionary:
	var a := _node(&"n_s_a", Vector2.ZERO)
	var middle := _node(&"n_s_m", Vector2(8.0, 0.0))
	var b := _node(&"n_s_b", Vector2(16.0, 0.0))
	return {
		"nodes": _nodes([a, middle, b]),
		"segments": _segments([
			_segment(&"seg_s_a", a, middle, profile),
			_segment(&"seg_s_b", middle, b, profile),
		]),
	}


## A 4-way junction on one profile: a centre node and four 40 m arms.
func _four_way(profile: RoadProfile) -> Dictionary:
	var center := _node(&"n_j_center", Vector2.ZERO)
	var east := _node(&"n_j_east", Vector2(40.0, 0.0))
	var north := _node(&"n_j_north", Vector2(0.0, -40.0))
	var west := _node(&"n_j_west", Vector2(-40.0, 0.0))
	var south := _node(&"n_j_south", Vector2(0.0, 40.0))
	return {
		"nodes": _nodes([center, east, north, west, south]),
		"segments": _segments([
			_segment(&"seg_j_east", center, east, profile),
			_segment(&"seg_j_north", center, north, profile),
			_segment(&"seg_j_west", center, west, profile),
			_segment(&"seg_j_south", center, south, profile),
		]),
	}


## The seam P3.3 item 5 needs: a metrics service that answers set_congestion.
## P3.2 does not ship one yet (CR-028), so the root must work with and without it.
class FakeMetrics:
	extends Node

	var calls: Array[Dictionary] = []

	func set_congestion(segment_id: StringName, saturation: float) -> void:
		calls.append({"segment": segment_id, "saturation": saturation})


## Stands in for the provider lane M registers under &"traffic" today (CR-032).
class FakeOverlay:
	extends RefCounted

	func get_overlay_group() -> StringName:
		return &"info"

	func get_overlay_label() -> String:
		return "Earlier traffic"

	func get_heatmap() -> Texture2D:
		return null
