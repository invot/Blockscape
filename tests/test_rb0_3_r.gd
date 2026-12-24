extends "res://tests/TestCase.gd"
## Wave 0 road behavior on an isolated graph. Keep the v1 fixture independent of serialization.

const District := preload("res://tests/acceptance/road_building/rb0/district.gd")
const Circuit := preload("res://systems/roads/StreetCircuit.gd")


func test_custom_street_split_and_trim() -> void:
	var counters := Ids.snapshot()
	var net := RoadNetwork.new()
	net.set_emissions_enabled(false)
	var profile := RoadProfile.new()
	profile.profile_id = &"eastbound"
	profile.lane_fwd = 2
	profile.lane_width = 3.0
	profile.sidewalk_l = 1.5
	profile.sidewalk_r = 1.5
	profile.parking_l = RoadProfile.Parking.NONE
	profile.recompute_cost()
	check_almost(profile.get_total_width(), 14.4, 0.001, "asymmetric width")
	check_eq(profile.cost_per_meter_cents, 3648, "11.4 m asphalt and 3 m sidewalk")
	var dividers := profile.get_divider_offsets()
	check_eq(dividers.size(), 1, "one same-direction boundary")
	if not dividers.is_empty():
		check_almost(dividers[0], 0.3, 0.001, "right parking shifts the divider off center")
	var west := net.add_node(Vector3.ZERO)
	var east := net.add_node(Vector3(60, 0, 0))
	var host := net.add_segment(west.id, east.id, profile)
	var right := host.sample_tangent(10.0).cross(Vector3.UP)
	check_true(right.is_equal_approx(Vector3.BACK), "eastbound right is positive Z")
	var allowed := net.plan_placement(west.id, west.position, Vector3(30, 0, 30), profile)
	var refused := net.plan_placement(west.id, west.position, Vector3(30, 0, 29), profile)
	check_true(allowed["ok"], "45 degrees is inclusive")
	check_false(refused["ok"], "below 45 degrees is refused")
	check_true(str(refused["reason"]).contains("acute"), "refused on angle")
	var wide := RoadProfile.new()
	wide.lane_fwd = 2
	check_almost(wide.get_total_width(), 19.0, 0.001, "one added lane with both parking strips")
	check_false(net.plan_placement(west.id, west.position, Vector3(0, 0, 50), wide)["ok"],
		"new construction respects the 16.8 m limit")
	check_eq(net.get_segment_count(), 1, "previews preserve the host")
	var split := net.split_segment(host.id, Vector2(23, 0))
	check_true(split["ok"], "split away from a dash boundary")
	if split["ok"]:
		var first := net.get_segment(split["segment_a"])
		var last := net.get_segment(split["segment_b"])
		check_almost(first.get_length(), 23.0, 0.01, "first child")
		check_almost(first.get_length() + last.get_length(), 60.0, 0.01, "length conserved")
		check_almost(last.uv_origin_m, 23.0, 0.01, "second child carries station")
		var mesh := RoadMeshBuilder.build(last, 2.0, 1.0)
		var surface := mesh.surface_find_by_name(RoadMeshBuilder.SURFACE_ASPHALT)
		check_true(surface >= 0, "trimmed asphalt exists")
		if surface >= 0:
			var uv: PackedVector2Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_TEX_UV2]
			var bounds := Vector2(INF, -INF)
			for sample in uv:
				bounds.x = minf(bounds.x, sample.y)
				bounds.y = maxf(bounds.y, sample.y)
			check_almost(bounds.x, 25.0, 0.01, "trim does not restart dash coordinates")
			check_almost(bounds.y, 59.0, 0.01, "far trim keeps station")
	net.free()
	Ids.restore(counters)


func test_generated_community_street() -> void:
	var counters := Ids.snapshot()
	var net := RoadNetwork.new()
	net.set_emissions_enabled(false)
	var planner := RoadBatchPlanner.new(net, RoadProfileLibrary.new(false))
	var table := planner.profile_table()
	check_almost(table[&"street"]["half_width"], 7.8, 0.001, "default street half width")
	check_almost(table[&"alley"]["half_width"], 2.8, 0.001, "shared alley half width")
	var graph := StreetGraph.new()
	var inset := PackedVector2Array([Vector2(10, -15), Vector2(80, -15), Vector2(80, 15), Vector2(10, 15)])
	GridPattern.build(graph, {"inset": inset, "frame_deg": 0.0, "local_half_width": 7.8},
		{"lot_depth_m": 30.0, "block_length_m": 100.0, "local_profile": &"street"})
	var edges: Array[Dictionary] = []
	for edge: Dictionary in graph.edges.values():
		var row := edge.duplicate(true)
		row["a_pos"] = graph.node_pos(row["a"])
		row["b_pos"] = graph.node_pos(row["b"])
		edges.append(row)
	check_eq(edges.size(), 1, "generator yields a single row")
	if edges.size() == 1:
		var quote := planner.plan(edges)
		check_true(quote["ok"], "generated street can be quoted")
		check_true(net.is_empty(), "dry run leaves graph empty")
		check_eq(Ids.snapshot(), counters, "dry run leaves ID counters untouched")
		var built := planner.apply(edges)
		check_true(built["ok"], "apply generated street")
		if built["ok"]:
			check_eq(quote["charge_cents"], 70 * 4072, "default street quote in cents")
			var ids: Array = built["key_to_segment_ids"][edges[0]["key"]]
			check_eq(ids.size(), 1, "stable community key maps to one span")
			if ids.size() == 1:
				var road := net.get_segment(ids[0])
				check_almost(road.get_length(), 70.0, 0.01, "clipped street length")
				check_almost(road.get_total_width(), 15.6, 0.001, "actual width agrees with preview")
				check_true(RoadMeshBuilder.build(road).get_surface_count() > 0, "generated street renders")
			check_true(planner.revert(built["before_state"]), "undo batch")
			check_true(planner.reapply(built["after_state"]), "replay batch")
			check_eq(net.capture_state(), built["after_state"], "replay preserves IDs")
	net.free()
	Ids.restore(counters)


func test_legacy_save_loop_and_contacts() -> void:
	var counters := Ids.snapshot()
	var net := RoadNetwork.new()
	net.set_emissions_enabled(false)
	var game := District.district()
	var path := "user://rb0_3_legacy_%d.res" % OS.get_process_id()
	var saved := ResourceSaver.save(game, path)
	check_eq(saved, OK, "persist v1 fixture")
	if saved == OK:
		var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
		check_true(loaded != null, "load independent disk copy")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		if loaded != null:
			check_eq(net.load_state(loaded.get_section(&"roads")), OK, "read original road section")
			check_true(net.get_segment(&"deck").is_bridge, "bridge flag survives")
			var walk := net.get_segment(&"walk")
			check_eq(walk.profile.surface, &"", "missing finish keeps old walk")
			check_almost(walk.get_total_width(), 3.2, 0.001, "legacy walk width")
			var brick := walk.profile.copy()
			brick.surface = PathSurfaces.BRICK
			brick.edge = PathSurfaces.EDGE_CLEAN
			brick.recompute_cost()
			var a := net.add_node(Vector3(-60, 0, 48))
			var b := net.add_node(Vector3(60, 0, 48))
			var paved := net.add_segment(a.id, b.id, brick)
			paved.path_id = &"garden_walk"
			var ribbons := PathRibbons.new()
			ribbons.setup(net)
			var lane := ribbons.surface_height_at(Vector2(-32, 1.7))
			var curb := ribbons.surface_height_at(Vector2(-32, 6.8))
			check_true(is_finite(lane) and is_finite(curb), "street contact exists on both bands")
			check_almost(curb - lane, 0.15, 0.001, "sidewalk step")
			var rows := ribbons.rows_of(walk.id)
			check_eq(rows.size(), 1, "legacy walk is one raised ribbon")
			if not rows.is_empty():
				var levels: PackedFloat32Array = rows[0]["level_y"]
				check_true(not levels.is_empty(), "legacy walk has level samples")
				if not levels.is_empty():
					check_almost(levels[levels.size() >> 1], curb, 0.001, "legacy walk meets sidewalk elevation")
			var surfaced := ribbons.rows_of(paved.id)
			check_eq(surfaced.size(), 1, "single brick ribbon")
			if not surfaced.is_empty():
				var offsets: PackedFloat32Array = surfaced[0]["offsets"]
				check_true(not offsets.is_empty(), "brick walk has offset samples")
				if not offsets.is_empty():
					check_almost(offsets[offsets.size() >> 1], 0.04, 0.001, "brick contact above grade")
			ribbons.close()
			_check_loop(net)
	net.free()
	Ids.restore(counters)


func _check_loop(net: RoadNetwork) -> void:
	var profile := net.get_segment(&"main").profile
	var se := net.add_node(Vector3(60, 0, 18), &"southeast")
	var sw := net.add_node(Vector3(0, 0, 18), &"southwest")
	net.add_segment(&"east", se.id, profile, PackedVector3Array(), &"return_a")
	net.add_segment(se.id, sw.id, profile, PackedVector3Array(), &"south")
	net.add_segment(sw.id, &"junction", profile, PackedVector3Array(), &"return_b")
	var before := net.save_state()
	var paths := Circuit.build(net, {}, {})
	check_true(not paths.is_empty(), "cosmetic circuit exists")
	check_eq(net.load_state(before), OK, "restore loop")
	check_eq(net.save_state(), before, "all IDs, profiles and control points survive")
	check_eq(net.get_segment(&"return_b").end_node_id, &"junction", "loop uses the original node")
	var restored := Circuit.build(net, {}, {})
	check_eq(restored.size(), paths.size(), "loop count survives")
	for i in mini(restored.size(), paths.size()):
		check_true(restored[i].get_point_position(0).is_equal_approx(
			restored[i].get_point_position(restored[i].point_count - 1)), "closed circuit")
		check_eq(restored[i].get_baked_points(), paths[i].get_baked_points(), "same directed travel")
