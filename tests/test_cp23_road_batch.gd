extends "res://tests/TestCase.gd"
## CP2.3 roads: the alley profile, the shared draft formula, and the batch planner
## (`&"road_batch"`). Design §6.3 edges, §8 commit, §10 seams; contract §14.3.
##
## No test touches pixels. The batch is checked for cost to the cent, for exact
## before/after state (ids included), for a dry run that consumes no ids, and for
## rollback of a failed middle edge.

var _library: RoadProfileLibrary = null
var _ids_before: Dictionary = {}
var _road_events := 0
var _watching := false


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	_ids_before = Ids.snapshot()
	Ids.reset()
	GridManager.reset()
	EconomyManager.reset()
	CommandStack.clear()
	RoadService.set_network(null)
	_library = RoadProfileLibrary.new(false)


func _end() -> void:
	_unwatch_road_events()
	Ids.restore(_ids_before)


func _count_road_event() -> void:
	if _watching:
		_road_events += 1


## Count road_network_changed from here on; the setup above is not counted.
func _watch_road_events() -> void:
	_road_events = 0
	_watching = true
	if not EventBus.road_network_changed.is_connected(_count_road_event):
		EventBus.road_network_changed.connect(_count_road_event)


func _unwatch_road_events() -> void:
	_watching = false
	if EventBus.road_network_changed.is_connected(_count_road_event):
		EventBus.road_network_changed.disconnect(_count_road_event)


func _network() -> RoadNetwork:
	var net := RoadNetwork.new()
	get_tree_root().add_child(net)
	return net


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if RoadService.get_network() == node:
		RoadService.set_network(null)
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _line(net: RoadNetwork, from: Vector3, to: Vector3, profile: RoadProfile) -> RoadSegment:
	var start := net.add_node(from)
	var end := net.add_node(to)
	return net.add_segment(start.id, end.id, profile)


func _planner(net: RoadNetwork) -> RoadBatchPlanner:
	return RoadBatchPlanner.new(net, _library)


func _edge(
	key: StringName, a_key: StringName, a_pos: Vector2, b_key: StringName, b_pos: Vector2
) -> Dictionary:
	return {
		"key": key,
		"a": a_key,
		"b": b_key,
		"a_pos": a_pos,
		"b_pos": b_pos,
		"class": &"alley",
		"profile_id": &"alley",
		"is_curve": false,
		"bulge": 0.0,
		"source": &"generated",
		"existing_segment_id": &"",
	}


## The acceptance fixture: a 2 x 2 alley grid, one T onto an existing street and one
## edge that crosses both that street and one grid edge (so its key maps to 3 spans
## and the split grid edge to 2).
func _grid() -> Array[Dictionary]:
	var edges: Array[Dictionary] = []
	edges.append(_edge(&"g:h1", &"n1", Vector2(20, 20), &"n2", Vector2(60, 20)))
	edges.append(_edge(&"g:v1", &"n1", Vector2(20, 20), &"n3", Vector2(20, 60)))
	edges.append(_edge(&"g:h2", &"n3", Vector2(20, 60), &"n4", Vector2(60, 60)))
	edges.append(_edge(&"g:v2", &"n2", Vector2(60, 20), &"n4", Vector2(60, 60)))
	edges.append(_edge(&"g:t", &"n1", Vector2(20, 20), &"t_end", Vector2(0, 20)))
	edges.append(_edge(&"g:x", &"x_a", Vector2(-40, 40), &"x_b", Vector2(40, 40)))
	return edges


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


func _button(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	return event


## Highest `<prefix>_<base36>` value in one capture list (`nodes` / `segments`).
func _max_id(state: Dictionary, list_key: String, id_prefix: String) -> int:
	var best := 0
	for raw in state.get(list_key, []):
		var row: Dictionary = raw
		best = maxi(best, _base36_value(String(row.get("id", "")), id_prefix))
	return best


func _base36_value(id_text: String, prefix: String) -> int:
	var head := prefix + "_"
	if not id_text.begins_with(head):
		return 0
	var digits := "0123456789abcdefghijklmnopqrstuvwxyz"
	var value := 0
	for i in range(head.length(), id_text.length()):
		var digit := digits.find(id_text[i].to_lower())
		if digit < 0:
			return 0
		value = value * 36 + digit
	return value


## The pre-CP2.3 `_build_draft` formula in (x, z), verbatim, as the parity oracle.
func _legacy_draft_2d(a: Vector2, b: Vector2, is_curve: bool, bulge: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not is_curve:
		out.append(a)
		out.append(b)
		return out
	var chord := b - a
	var length := chord.length()
	if length < 0.001:
		out.append(a)
		out.append(b)
		return out
	var direction := chord / length
	var clamped := clampf(bulge, -length * 0.6, length * 0.6)
	var normal := Vector2(-direction.y, direction.x)
	var control_a := a + chord / 3.0 + normal * clamped
	var control_b := a + chord * (2.0 / 3.0) + normal * clamped
	var steps := maxi(4, int(ceil(length / 2.0)))
	for i in steps + 1:
		var t := float(i) / float(steps)
		var inverse := 1.0 - t
		out.append(
			a * (inverse * inverse * inverse)
			+ control_a * (3.0 * inverse * inverse * t)
			+ control_b * (3.0 * inverse * t * t)
			+ b * (t * t * t)
		)
	return out


# --- alley profile ----------------------------------------------------------

func test_alley_profile_is_a_narrow_marking_free_carriageway() -> void:
	_begin()
	var profile := _library.get_profile(&"alley")
	check_true(profile != null, "the alley profile is built in")
	if profile != null:
		check_eq(int(profile.kind), int(RoadProfile.Kind.ALLEY), "it has its own kind")
		check_false(profile.is_path(), "an alley is a carriageway, not a ribbon")
		var width := profile.get_total_width()
		check_true(width >= 5.5 and width <= 6.0, "5.5-6.0 m shared carriageway (%.2f m)" % width)
		check_almost(width, 5.6, 0.001, "two 2.8 m lanes")
		check_almost(profile.get_sidewalk_width(), 0.0, 0.0001, "no sidewalks")
		check_eq(int(profile.parking_l), int(RoadProfile.Parking.NONE), "no parking (left)")
		check_eq(int(profile.parking_r), int(RoadProfile.Parking.NONE), "no parking (right)")
		check_eq(int(profile.median_type), int(RoadProfile.Median.NONE), "no median")
		check_true(profile.get_marking_bands().is_empty(), "no edge lines and no centre pair")
		check_true(profile.get_divider_offsets().is_empty(), "no dashed dividers")
		var asphalt := 0.0
		for band in profile.get_bands():
			check_eq(
				int(band["surface"]), int(RoadProfile.Surface.ASPHALT), "every band is asphalt"
			)
			asphalt += float(band["b"]) - float(band["a"])
		check_almost(asphalt, width, 0.0001, "the bands cover the whole carriageway")
		check_eq(typeof(profile.cost_per_meter_cents), TYPE_INT, "the price is integer cents")
		check_eq(profile.cost_per_meter_cents, 1232, "5.6 m of asphalt at 220 cents/m²")
		check_true(
			profile.cost_per_meter_cents < _library.get_profile(&"street").cost_per_meter_cents,
			"an alley costs less than a street"
		)

		var wild := profile.copy()
		wild.lane_width = 12.0
		wild.sidewalk_l = -3.0
		wild.sanitise()
		check_true(wild.lane_width <= RoadProfile.LANE_WIDTH_MAX, "lane width clamps")
		check_almost(wild.sidewalk_l, 0.0, 0.0001, "a negative sidewalk clamps to zero")
		check_true(wild.get_total_width() >= RoadProfile.MIN_TOTAL_WIDTH, "still drivable")
		wild.recompute_cost()
		check_true(wild.cost_per_meter_cents >= 1, "and still priced")

		var net := _network()
		var segment := _line(net, Vector3.ZERO, Vector3(30, 0, 0), profile)
		var mesh := RoadMeshBuilder.build(segment)
		check_eq(mesh.get_surface_count(), 1, "an alley extrudes asphalt only")
		if mesh.get_surface_count() > 0:
			check_eq(
				mesh.surface_get_name(0), RoadMeshBuilder.SURFACE_ASPHALT,
				"and the surface is the carriageway"
			)
			var arrays := mesh.surface_get_arrays(0)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if vertices.size() >= 3 and indices.size() >= 3:
				check_true(
					Geom2D.faces_up(vertices[indices[0]], vertices[indices[1]], vertices[indices[2]]),
					"and it faces up like every other surface"
				)
		_dispose(net)
	_end()


# --- draft formula ----------------------------------------------------------

func test_sample_draft_2d_matches_the_legacy_formula_for_20_inputs() -> void:
	_begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261211
	var compared := 0
	for i in 20:
		var a := Vector2(rng.randf_range(-200.0, 200.0), rng.randf_range(-200.0, 200.0))
		var b := Vector2(rng.randf_range(-200.0, 200.0), rng.randf_range(-200.0, 200.0))
		var is_curve := i % 2 == 0
		var bulge := rng.randf_range(-500.0, 500.0)
		var got := RoadNetwork.sample_draft_2d(a, b, is_curve, bulge)
		var want := _legacy_draft_2d(a, b, is_curve, bulge)
		check_eq(got.size(), want.size(), "input %d keeps the legacy sample count" % i)
		if got.size() != want.size():
			continue
		var worst := 0.0
		for j in got.size():
			worst = maxf(worst, got[j].distance_to(want[j]))
		check_lt(worst, 0.0001, "input %d matches the legacy cubic" % i)
		compared += 1
	check_eq(compared, 20, "all 20 random inputs were comparable")
	check_eq(RoadNetwork.sample_draft_2d(Vector2.ZERO, Vector2(10, 0), false, 0.0).size(), 2,
		"a straight draft is exactly two points")
	check_eq(RoadNetwork.sample_draft_2d(Vector2.ZERO, Vector2(10, 0), true, 0.0).size(),
		maxi(4, int(ceil(10.0 / 2.0))) + 1, "a curve samples every 2 m with at least 4 steps")
	_end()


func test_sample_draft_2d_matches_roaddraftmath() -> void:
	_begin()
	var path := "res://systems/community/generation/RoadDraftMath.gd"
	if not ResourceLoader.exists(path):
		check_true(true, "RoadDraftMath is absent; parity skipped with a note")
		_end()
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261212
	var compared := 0
	for i in 20:
		var a := Vector2(rng.randf_range(-200.0, 200.0), rng.randf_range(-200.0, 200.0))
		var b := Vector2(rng.randf_range(-200.0, 200.0), rng.randf_range(-200.0, 200.0))
		var is_curve := i % 3 != 1
		var bulge := rng.randf_range(-500.0, 500.0)
		var ours := RoadNetwork.sample_draft_2d(a, b, is_curve, bulge)
		var theirs := RoadDraftMath.sample_draft_2d(a, b, is_curve, bulge)
		check_eq(ours.size(), theirs.size(), "input %d has matching sample counts" % i)
		if ours.size() != theirs.size():
			continue
		var worst := 0.0
		for j in ours.size():
			worst = maxf(worst, ours[j].distance_to(theirs[j]))
		check_lt(worst, 0.0005, "input %d has no drift between lanes" % i)
		compared += 1
	check_eq(compared, 20, "all 20 random inputs were comparable")
	_end()


# --- batch planner ----------------------------------------------------------

func test_plan_is_a_dry_run_with_the_exact_charge() -> void:
	_begin()
	var net := _network()
	_line(net, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var before := net.capture_state()
	var counters := Ids.snapshot()
	var planner := _planner(net)
	var edges := _grid()
	var result := planner.plan(edges)
	check_true(bool(result["ok"]), "the six-edge grid plans")
	if bool(result["ok"]):
		check_eq(String(result["reason"]), "", "a successful plan has no reason")
		check_eq(StringName(result["failed_key"]), &"", "and no failed key")
		var per: Dictionary = result["per_edge_cents"]
		var expected := 0
		for edge in edges:
			var draft := RoadNetwork.sample_draft_2d(
				edge["a_pos"] as Vector2, edge["b_pos"] as Vector2, false, 0.0
			)
			var length := 0.0
			for i in range(1, draft.size()):
				length += draft[i - 1].distance_to(draft[i])
			var quote := _library.get_profile(&"alley").get_cost_cents(length)
			check_eq(int(per.get(edge["key"], -1)), quote, "%s quotes its own length" % edge["key"])
			expected += quote
		check_eq(int(result["charge_cents"]), expected, "the charge is the sum of the edges")
		check_eq(int(result["charge_cents"]), 320_320, "260 m of alley at 1232 cents/m")
		check_eq(net.capture_state(), before, "the dry run left the live graph untouched")
		check_eq(Ids.snapshot(), counters, "the dry run consumed no ids")
		check_eq(net.get_segment_count(), 1, "the existing road is the only segment")
		_dispose(net)
	_end()


func test_apply_then_revert_and_reapply_restore_exactly() -> void:
	_begin()
	var net := _network()
	_line(net, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var before := net.capture_state()
	var segments_before := net.get_segment_count()
	var nodes_before := net.get_node_count()
	var planner := _planner(net)
	var edges := _grid()
	var result := planner.apply(edges)
	check_true(bool(result["ok"]), "the batch applies")
	if bool(result["ok"]):
		var after: Dictionary = result["after_state"]
		var segments: Dictionary = result["key_to_segment_ids"]
		var nodes: Dictionary = result["key_to_node_ids"]
		check_true(net.get_segment_count() > segments_before, "the batch built segments")
		check_true(net.get_node_count() > nodes_before, "and nodes")
		for edge in edges:
			var key: StringName = edge["key"]
			var ids: Array = segments.get(key, [])
			check_true(ids.size() >= 1, "%s maps to at least one segment" % key)
			for raw in ids:
				check_true(net.get_segment(StringName(raw)) != null, "%s: %s exists" % [key, raw])
			var node_ids: Array = nodes.get(key, [])
			check_eq(node_ids.size(), 2, "%s maps to its two nodes" % key)
			for raw in node_ids:
				check_true(net.get_road_node(StringName(raw)) != null, "%s: node %s exists" % [key, raw])
		check_eq((segments[&"g:h1"] as Array).size(), 1, "a plain edge is one segment")
		check_eq((segments[&"g:v1"] as Array).size(), 2, "the crossing splits it in two")
		check_eq((segments[&"g:x"] as Array).size(), 3, "the crossing edge is three spans")
		check_eq((segments[&"g:t"] as Array).size(), 1, "the T is one segment")

		check_true(planner.revert(result["before_state"]), "revert restores")
		check_eq(
			first_difference(net.capture_state(), before, ""), "",
			"every segment id, node id and point is back"
		)
		check_eq(net.get_segment_count(), segments_before, "segment count restored")
		check_eq(net.get_node_count(), nodes_before, "node count restored")

		check_true(planner.reapply(after), "reapply restores the build")
		check_eq(
			first_difference(net.capture_state(), after, ""), "",
			"redo reproduces identical ids"
		)
		check_eq(net.get_segment_count(), (after["segments"] as Array).size(),
			"segment count matches the after state")
		_dispose(net)
	_end()


func test_a_failing_middle_edge_rolls_the_whole_batch_back() -> void:
	_begin()
	var net := _network()
	_line(net, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var before := net.capture_state()
	var segments_before := net.get_segment_count()
	var nodes_before := net.get_node_count()
	var planner := _planner(net)
	var edges: Array[Dictionary] = []
	edges.append(_edge(&"g:ok1", &"f:a", Vector2(100, 100), &"f:b", Vector2(140, 100)))
	edges.append(_edge(&"g:bad", &"f:b", Vector2(140, 100), &"f:c", Vector2(140, 101)))
	edges.append(_edge(&"g:ok2", &"f:c", Vector2(140, 101), &"f:d", Vector2(100, 101)))
	var planned := planner.plan(edges)
	check_false(bool(planned["ok"]), "the dry run refuses a 1 m edge")
	check_eq(StringName(planned["failed_key"]), &"g:bad", "and names the failing key")
	var result := planner.apply(edges)
	check_false(bool(result["ok"]), "apply refuses the batch")
	check_eq(StringName(result["failed_key"]), &"g:bad", "the failed key comes back")
	check_eq(
		first_difference(net.capture_state(), before, ""), "",
		"the successfully built first edge is rolled back"
	)
	check_eq(net.get_segment_count(), segments_before, "segment count unchanged")
	check_eq(net.get_node_count(), nodes_before, "node count unchanged")
	var single: Array[Dictionary] = [edges[0]]
	var one := planner.apply(single)
	check_true(bool(one["ok"]), "the first edge alone applies")
	check_eq(net.get_segment_count(), segments_before + 1, "and builds one segment")
	_dispose(net)
	_end()


## CP1.3 clips an existing road into one span per stretch inside the boundary, each under
## its own key (`g:existing:<segment>:<index>`). apply() must neither rebuild nor charge
## those rows, and every span key maps back to the one existing segment.
func test_existing_road_spans_are_mapped_not_rebuilt() -> void:
	_begin()
	var net := _network()
	var road := _line(net, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var before := net.capture_state()
	var segments_before := net.get_segment_count()
	var nodes_before := net.get_node_count()
	var planner := _planner(net)
	var edges: Array[Dictionary] = []
	var first := _edge(&"g:existing:1", &"s0", Vector2(0, 0), &"s1", Vector2(0, 30))
	first["source"] = &"existing"
	first["existing_segment_id"] = road.id
	first["points"] = PackedVector2Array([Vector2(0, 0), Vector2(0, 15), Vector2(0, 30)])
	edges.append(first)
	var second := _edge(&"g:existing:1:1", &"s2", Vector2(0, 50), &"s3", Vector2(0, 80))
	second["source"] = &"existing"
	second["existing_segment_id"] = road.id
	second["points"] = PackedVector2Array([Vector2(0, 50), Vector2(0, 65), Vector2(0, 80)])
	edges.append(second)
	var planned := planner.plan(edges)
	check_true(bool(planned["ok"]), "existing spans plan")
	check_eq(int(planned["charge_cents"]), 0, "an existing road is free")
	var result := planner.apply(edges)
	check_true(bool(result["ok"]), "existing spans apply")
	if bool(result["ok"]):
		check_eq(net.get_segment_count(), segments_before, "nothing is rebuilt")
		check_eq(net.get_node_count(), nodes_before, "and no node is invented")
		check_eq(
			first_difference(net.capture_state(), before, ""), "",
			"the graph is untouched"
		)
		var segments: Dictionary = result["key_to_segment_ids"]
		for key in [&"g:existing:1", &"g:existing:1:1"]:
			var ids: Array = segments.get(key, [])
			check_true(ids.has(road.id), "%s maps back to the one existing segment" % key)
		check_true(planner.revert(result["before_state"]), "revert still restores")
	_dispose(net)
	_end()


## Normal entry, end to end: the picker action (`road_pick:alley`, what Build > Roads
## sends) selects the profile, the armed tool draws a segment, and that segment renders
## one asphalt surface with no sidewalk and no markings.
func test_picker_entry_builds_a_marking_free_alley() -> void:
	_begin()
	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	check_true(packed != null, "RoadRoot.tscn loads")
	if packed != null:
		var root := packed.instantiate() as RoadRoot
		get_tree_root().add_child(root)
		check_true(root.pick_variant(&"alley"), "the picker action selects the alley")
		check_eq(root.get_picked_variant_id(), &"alley", "the draft is the alley")
		var tool := root.get_node("%RoadTool") as RoadTool
		check_true(ToolService.get_active_tool() == tool, "selecting a variant arms the road tool")
		tool.handle_pointer(_button(true), _hit(80.0, 80.0))
		tool.handle_pointer(InputEventMouseMotion.new(), _hit(110.0, 80.0))
		tool.handle_pointer(_button(false), _hit(110.0, 80.0))
		var net := root.get_node("%RoadNetwork") as RoadNetwork
		check_eq(net.get_segment_count(), 0, "the drawn alley waits in the road plan")
		check_true(ToolService.road_plan_intent(&"apply"), "the road plan applies")
		check_eq(net.get_segment_count(), 1, "the drawn alley is one segment")
		if net.get_segment_count() > 0:
			var segment := net.get_segments()[0]
			check_true(segment.profile != null, "it carries a profile")
			if segment.profile != null:
				check_eq(segment.profile.profile_id, &"alley", "built with the alley profile")
				check_eq(
					int(segment.profile.kind), int(RoadProfile.Kind.ALLEY), "of the alley kind"
				)
				check_almost(
					segment.profile.get_sidewalk_width(), 0.0, 0.0001, "no sidewalks are drawn"
				)
				check_true(
					segment.profile.get_marking_bands().is_empty(), "no paint bands are drawn"
				)
				check_almost(segment.profile.get_total_width(), 5.6, 0.001, "5.6 m wide")
			var mesh := RoadMeshBuilder.build(segment)
			check_eq(mesh.get_surface_count(), 1, "the drawn alley renders one surface")
			if mesh.get_surface_count() > 0:
				check_eq(
					mesh.surface_get_name(0), RoadMeshBuilder.SURFACE_ASPHALT,
					"and it is the asphalt carriageway"
				)
		var parent := root.get_parent()
		if parent != null:
			parent.remove_child(root)
		root.free()
	check_false(RoadService.is_ready(), "freeing the root detaches the facade")
	_end()


## The height half of the draft contract CP4.1 depends on: the built 3D centreline is
## `sample_draft_2d` lifted onto the straight start->end grade, sample for sample.
func test_draft_lift_and_sampling_match_sample_draft_2d() -> void:
	_begin()
	var net := _network()
	var profile := _library.get_profile(&"alley")
	var placed := net.plan_placement(
		&"", Vector3(10, 2.5, 10), Vector3(70, 4.0, 10), profile, true, 8.0
	)
	check_true(bool(placed["ok"]), "a raised curve plans")
	if bool(placed["ok"]):
		var draft: PackedVector3Array = placed["draft"]
		var expected := RoadNetwork.sample_draft_2d(Vector2(10, 10), Vector2(70, 10), true, 8.0)
		check_eq(draft.size(), expected.size(), "the 3D draft has the 2D sample count")
		check_eq(draft.size(), maxi(4, int(ceil(60.0 / 2.0))) + 1, "60 m at 2 m per step")
		var worst_plan := 0.0
		var worst_grade := 0.0
		var last := expected.size() - 1
		for i in mini(draft.size(), expected.size()):
			worst_plan = maxf(
				worst_plan, Vector2(draft[i].x, draft[i].z).distance_to(expected[i])
			)
			var want_y := lerpf(2.5, 4.0, 0.0 if last <= 0 else float(i) / float(last))
			worst_grade = maxf(worst_grade, absf(draft[i].y - want_y))
		check_lt(worst_plan, 0.0001, "x/z parity with sample_draft_2d")
		check_lt(worst_grade, 0.0001, "y is the straight start->end grade")
		check_almost(draft[0].y, 2.5, 0.0001, "the start keeps its elevation")
		check_almost(draft[draft.size() - 1].y, 4.0, 0.0001, "the end keeps its elevation")
	var flat := net.plan_placement(
		&"", Vector3(20, 1.0, 40), Vector3(60, 3.0, 40), profile
	)
	check_true(bool(flat["ok"]), "a raised straight plans")
	if bool(flat["ok"]):
		var line: PackedVector3Array = flat["draft"]
		check_eq(line.size(), 2, "a straight draft is two points")
		check_almost(line[0].y, 1.0, 0.0001, "start elevation")
		check_almost(line[1].y, 3.0, 0.0001, "end elevation")
	_dispose(net)
	_end()


## Review-fix: a refused batch is atomic down to the allocator and the bus. The ids it
## issued never left the planner, so restoring the counters cannot collide, and nothing
## observable changed, so no listener should hear about it.
func test_failed_batch_restores_the_allocator_and_emits_nothing() -> void:
	_begin()
	var net := _network()
	_line(net, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var planner := _planner(net)
	var edges: Array[Dictionary] = []
	edges.append(_edge(&"g:ok", &"k:a", Vector2(100, 100), &"k:b", Vector2(140, 100)))
	edges.append(_edge(&"g:bad", &"k:b", Vector2(140, 100), &"k:c", Vector2(140, 101)))
	var counters := Ids.snapshot()
	var before := net.capture_state()
	_watch_road_events()
	var result := planner.apply(edges)
	var emitted := _road_events
	_unwatch_road_events()
	check_false(bool(result["ok"]), "the batch is refused")
	check_eq(emitted, 0, "a refused batch emits no road_network_changed")
	check_eq(Ids.snapshot(), counters, "the allocator is exactly where it was, not merely caught up")
	check_eq(first_difference(net.capture_state(), before, ""), "", "the graph is rolled back")
	var next_node := net.add_node(Vector3(150, 0, 150))
	check_eq(
		_base36_value(String(next_node.id), "node"), int(counters.get("node", 0)) + 1,
		"the refused attempt burnt no id: the next node continues the sequence"
	)
	_dispose(net)
	_end()


## Review-fix: a successful batch advances the allocator exactly to its own ids, and
## ordinary undo/redo restores the graph without ever winding those counters back.
func test_successful_batch_advances_the_allocator_by_its_own_ids() -> void:
	_begin()
	var net := _network()
	_line(net, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var planner := _planner(net)
	var counters := Ids.snapshot()
	var result := planner.apply(_grid())
	check_true(bool(result["ok"]), "the batch applies")
	if bool(result["ok"]):
		var after_counters := Ids.snapshot()
		var after: Dictionary = result["after_state"]
		check_true(
			int(after_counters.get("node", 0)) > int(counters.get("node", 0)),
			"the node counter advanced"
		)
		check_true(
			int(after_counters.get("seg", 0)) > int(counters.get("seg", 0)),
			"the segment counter advanced"
		)
		check_eq(
			int(after_counters.get("node", 0)), _max_id(after, "nodes", "node"),
			"the node counter is exactly the highest issued node id"
		)
		check_eq(
			int(after_counters.get("seg", 0)), _max_id(after, "segments", "seg"),
			"the segment counter is exactly the highest issued segment id"
		)
		check_true(
			int(result["after_revision"]) > int(result["before_revision"]),
			"the batch advanced the network revision"
		)
		check_true(planner.revert(result["before_state"]), "revert")
		check_eq(Ids.snapshot(), after_counters, "ordinary undo never rewinds the allocator")
		check_true(planner.reapply(result["after_state"]), "reapply")
		check_eq(Ids.snapshot(), after_counters, "redo never rewinds it either")
		check_eq(
			int(planner.after_revision), int(result["after_revision"]),
			"the planner keeps the revision CP4.1 records"
		)
	_dispose(net)
	_end()


## Review-fix: the captured dictionaries are snapshots, not views. Apply/revert/reapply
## leave them byte-stable, and repeating an undo or redo lands on the same graph.
func test_captured_snapshots_are_stable_and_idempotent() -> void:
	_begin()
	var net := _network()
	_line(net, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var planner := _planner(net)
	var before := net.capture_state()
	var before_hash := hash_of(before)
	var result := planner.apply(_grid())
	check_true(bool(result["ok"]), "the batch applies")
	if bool(result["ok"]):
		var after: Dictionary = result["after_state"]
		var after_hash := hash_of(after)
		check_eq(hash_of(before), before_hash, "apply does not mutate the caller's before snapshot")
		check_eq(hash_of(after), after_hash, "the returned after snapshot is self-consistent")
		check_true(planner.revert(before), "revert to the captured before state")
		check_eq(hash_of(before), before_hash, "revert does not mutate the snapshot")
		check_true(planner.revert(before), "revert is idempotent")
		check_eq(first_difference(net.capture_state(), before, ""), "", "and lands on the same graph")
		check_true(planner.reapply(after), "reapply the after state")
		check_eq(hash_of(after), after_hash, "reapply does not mutate the snapshot")
		check_true(planner.reapply(after), "reapply is idempotent")
		check_eq(first_difference(net.capture_state(), after, ""), "", "and reproduces the same graph")
	_dispose(net)
	_end()


## Review-fix: revert/reapply are content-guarded. An unrelated road edit made after the
## batch survives an undo or redo attempt instead of being silently rewritten.
func test_revert_refuses_to_clobber_an_unrelated_edit() -> void:
	_begin()
	var net := _network()
	_line(net, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var planner := _planner(net)
	var result := planner.apply(_grid())
	check_true(bool(result["ok"]), "the batch applies")
	if bool(result["ok"]):
		var stray := net.add_node(Vector3(150, 0, 150))
		var with_stray := net.capture_state()
		check_false(planner.revert(result["before_state"]), "undo refuses once an unrelated edit landed")
		check_eq(
			first_difference(net.capture_state(), with_stray, ""), "",
			"and leaves that edit untouched"
		)
		check_true(net.get_road_node(stray.id) != null, "the unrelated node survives")

	var other := _network()
	_line(other, Vector3(0, 0, 0), Vector3(0, 0, 80), _library.get_profile(&"street"))
	var planner2 := _planner(other)
	var second := planner2.apply(_grid())
	check_true(bool(second["ok"]), "a second batch applies")
	if bool(second["ok"]):
		check_true(planner2.revert(second["before_state"]), "its undo succeeds on an untouched graph")
		var stray2 := other.add_node(Vector3(160, 0, 160))
		var with_stray2 := other.capture_state()
		check_false(planner2.reapply(second["after_state"]), "redo refuses over an unrelated edit")
		check_eq(
			first_difference(other.capture_state(), with_stray2, ""), "",
			"and leaves it untouched too"
		)
		check_true(other.get_road_node(stray2.id) != null, "the unrelated node survives the refused redo")
	_dispose(net)
	_dispose(other)
	_end()


func test_road_batch_key_registers_and_unregisters() -> void:
	_begin()
	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	check_true(packed != null, "RoadRoot.tscn loads")
	if packed != null:
		var root := packed.instantiate()
		get_tree_root().add_child(root)
		var service := ServiceLocator.get_service(&"road_batch")
		check_true(service is RoadBatchPlanner, "RoadRoot registers &\"road_batch\"")
		check_true(ServiceLocator.has_service(&"road_batch"), "the key is present")
		if service is RoadBatchPlanner:
			var planner := service as RoadBatchPlanner
			var table := planner.profile_table()
			check_true(table.has(&"alley"), "the table offers the alley")
			check_true(table.has(&"street"), "and the built-ins")
			if table.has(&"alley"):
				var row: Dictionary = table[&"alley"]
				check_almost(float(row["half_width"]), 2.8, 0.001, "alley half width")
				check_eq(int(row["cost_cents_per_100m"]), 123_200, "alley cost per 100 m")
				check_eq(StringName(row["kind"]), &"alley", "alley kind name")
			var draft := planner.sample_draft_2d(Vector2.ZERO, Vector2(10, 0), false, 0.0)
			check_eq(draft.size(), 2, "the service exposes the draft formula")
			var ids := Ids.snapshot()
			check_eq(planner.plan(_grid())["ok"], true, "the service plans the grid")
			check_eq(Ids.snapshot(), ids, "and the dry run still consumes no ids")
		var parent := root.get_parent()
		if parent != null:
			parent.remove_child(root)
		root.free()
		check_eq(ServiceLocator.get_service(&"road_batch"), null, "freeing the root unregisters the key")
	_end()
