extends "res://tests/TestCase.gd"
## Cul-de-sacs in a finished community have their own row of lots behind the bulb, so
## lots wrap round the turning head and extend beyond the end of the street.


func test_cul_de_sac_lots_extend_past_the_end_of_the_street() -> void:
	var plan := _rectangle(220.0, 190.0, &"grid")
	plan.params.land_use = &"housing"
	plan.params.lot_width_m = 18.0
	plan.params.lot_depth_m = 28.0
	plan.params.sanitise()
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	var result := PlanEvaluator.evaluate(snapshot)
	var graph: Dictionary = result.get("street_graph", {})
	var nodes := {}
	for raw in graph.get("nodes", []) as Array:
		var node: Dictionary = raw
		nodes[StringName(node.get("key", &""))] = node
	var bulbs: Array[StringName] = []
	for key in nodes:
		if StringName((nodes[key] as Dictionary).get("kind", &"")) == &"bulb":
			bulbs.append(key as StringName)
	check_true(not bulbs.is_empty(), "the layout makes at least one cul-de-sac (got %d)" % bulbs.size())
	for bulb_key in bulbs:
		var bulb: Vector2 = (nodes[bulb_key] as Dictionary)["pos"]
		var neighbour := _neighbour_of(graph, bulb_key, nodes)
		check_true(neighbour != bulb, "%s is the end of a street" % bulb_key)
		var inward := (bulb - neighbour).normalized()
		var beyond := 0
		for raw in result.get("lots", []) as Array:
			var lot: Dictionary = raw
			if StringName(lot.get("kind", &"")) != &"lot":
				continue
			var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
			if polygon.is_empty():
				continue
			var centre := Vector2.ZERO
			for point in polygon:
				centre += point
			centre /= float(polygon.size())
			if (centre - bulb).dot(inward) > 1.0 and centre.distance_to(bulb) < 80.0 \
					and float(lot.get("area_m2", 0.0)) > 100.0:
				beyond += 1
		check_true(beyond >= 1, "%s has lots that extend beyond the bulb (got %d)" % [bulb_key, beyond])


## Every layout, on square and slanted land: no fans of slivers, no lost lots, nothing blocked.
func test_every_layout_fills_square_and_slanted_land() -> void:
	for corners in [
		[Vector2(-80, -65), Vector2(80, -65), Vector2(80, 65), Vector2(-80, 65)],
		[Vector2(-70, -90), Vector2(60, -80), Vector2(120, 90), Vector2(-110, 95)],
		[Vector2(-60, -95), Vector2(60, -95), Vector2(115, 0), Vector2(60, 95), Vector2(-60, 95), Vector2(-115, 0)],
	]:
		for pattern in PlanParams.PATTERNS:
			var plan := _rectangle(160.0, 130.0, pattern)
			_use_corners(plan, corners)
			var result := _evaluate_lots(plan, Vector2(18.0, 28.0))
			var label := "%d corners %s" % [corners.size(), pattern]
			var greens := 0
			var tiny := 0
			var total := 0.0
			for raw in result.get("lots", []) as Array:
				var lot: Dictionary = raw
				if StringName(lot["kind"]) == &"commons":
					greens += 1
				else:
					total += float(lot["area_m2"])
					tiny += int(float(lot["area_m2"]) < 18.0 * 28.0 * 0.35)
			check_true(greens <= 8, "%s: open land stays in whole pieces (%d)" % [label, greens])
			check_true(tiny <= 2, "%s: lots are usable (%d tiny)" % [label, tiny])
			check_true(total >= absf(Geom2D.signed_area(PackedVector2Array(corners))) * 0.65,
				"%s: lots take the land the streets do not (%.0f m²)" % [label, total])
			check_true(ValidationGates.blocking(ValidationGates.run(result, {}) + (result["issues"] as Array)).is_empty(),
				"%s: nothing blocks the build" % label)


func test_courts_fan_lots_round_the_turning_heads() -> void:
	var grid := _evaluate_lots(_rectangle(220.0, 190.0, &"grid"), Vector2(18.0, 28.0))
	var courts := _evaluate_lots(_rectangle(220.0, 190.0, &"courts"), Vector2(18.0, 28.0))
	check_ne(var_to_str(grid["lots"]), var_to_str(courts["lots"]), "Courts is a layout of its own")
	for raw in (courts["street_graph"] as Dictionary)["nodes"] as Array:
		var node: Dictionary = raw
		if StringName(node["kind"]) != &"bulb":
			continue
		var facing := 0
		for row in courts["lots"] as Array:
			var lot: Dictionary = row
			if StringName(lot["kind"]) != &"lot":
				continue
			for point in lot["polygon"] as PackedVector2Array:
				if point.distance_to(node["pos"]) < BlockExtractor.TURNING_HEAD_RADIUS_M + 0.1:
					facing += 1
					break
		check_true(facing >= 4, "%s has lots all round it (%d)" % [node["key"], facing])


func test_a_community_keeps_the_layout_it_was_built_with() -> void:
	var plan := _rectangle(220.0, 190.0, &"grid")
	var fresh := _evaluate_lots(plan, Vector2(18.0, 28.0))
	var again := CommunityPlan.from_save_dict(plan.to_save_dict())
	check_eq(again.params.layout, PlanParams.LAYOUT, "a save remembers the layout")
	var old := plan.params.to_dict()
	old.erase("layout")
	check_eq(PlanParams.from_dict(old).layout, 1, "a save from before keeps the old one")
	plan.params.layout = 1
	var before := _evaluate_lots(plan, Vector2(18.0, 28.0))
	check_ne(var_to_str(fresh["lots"]), var_to_str(before["lots"]), "and the old layout still draws as it did")


func test_a_point_well_inside_a_sampled_outline_is_inside() -> void:
	var corners := [Vector2(-70, -90), Vector2(60, -80), Vector2(120, 90), Vector2(-110, 95)]
	var ring := PackedVector2Array()
	for i in corners.size():
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % corners.size()]
		var steps := int(a.distance_to(b))
		for k in steps:
			ring.append(a.lerp(b, float(k) / float(steps)))
	var wrong := 0
	for x in range(-65, 60, 3):
		for y in range(-75, 85, 3):
			wrong += int(not Geom2D.point_in_polygon(Vector2(x, y) + Vector2(0.317, 0.291), ring))
	check_eq(wrong, 0, "no inside point reads as outside")
	check_false(Geom2D.point_in_polygon(Vector2(-105, -60), ring), "an outside point stays outside")


func test_lots_beside_the_entrance_are_rectangular() -> void:
	var plan := _rectangle(160.0, 130.0, &"grid")
	plan.params.land_use = &"housing"
	plan.params.lot_width_m = 12.0
	plan.params.lot_depth_m = 20.0
	plan.params.block_length_m = 60.0
	plan.params.sanitise()
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	var result := PlanEvaluator.evaluate(snapshot)
	var lots: Array = result.get("lots", []) as Array
	check_true(not lots.is_empty(), "the layout makes lots")
	var leaning := 0
	var worst := 0.0
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) != &"lot":
			continue
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		for i in polygon.size():
			var edge := polygon[(i + 1) % polygon.size()] - polygon[i]
			if edge.length() < 8.0:
				continue
			var angle: float = fmod(absf(rad_to_deg(atan2(edge.y, edge.x))), 90.0)
			if angle > 8.0 and angle < 82.0:
				leaning += 1
				worst = maxf(worst, edge.length())
	check_eq(leaning, 0, "no lot has a slanted edge longer than 8 m near a turning head (worst %.1f m)" % worst)


func _neighbour_of(graph: Dictionary, bulb_key: StringName, nodes: Dictionary) -> Vector2:
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var other := StringName("")
		if StringName(str(edge.get("a", ""))) == bulb_key:
			other = StringName(str(edge.get("b", "")))
		elif StringName(str(edge.get("b", ""))) == bulb_key:
			other = StringName(str(edge.get("a", "")))
		if other != &"" and nodes.has(other):
			return (nodes[other] as Dictionary)["pos"]
	return (nodes[bulb_key] as Dictionary)["pos"]


func _use_corners(plan: CommunityPlan, corners: Array) -> void:
	plan.edges.clear()
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)


func _evaluate_lots(plan: CommunityPlan, size: Vector2) -> Dictionary:
	plan.params.land_use = &"housing"
	plan.params.lot_width_m = size.x
	plan.params.lot_depth_m = size.y
	plan.params.sanitise()
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	return PlanEvaluator.evaluate(snapshot)


func _rectangle(width: float, depth: float, pattern: StringName) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"cp_culdesac"
	plan.name = "Cul-de-sac"
	var corners := [
		Vector2(-width * 0.5, -depth * 0.5), Vector2(width * 0.5, -depth * 0.5),
		Vector2(width * 0.5, depth * 0.5), Vector2(-width * 0.5, depth * 0.5),
	]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	var entry := EntryNode.new()
	entry.id = &"entry_road"
	entry.edge_index = 2
	entry.t_along_edge = 0.5
	entry.mode = EntryNode.Mode.ROAD
	plan.entries.append(entry)
	plan.params.pattern = pattern
	plan.params.seed = 9
	plan.sanitise()
	return plan
