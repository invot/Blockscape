extends "res://tests/TestCase.gd"
## CR-212: the three road-pack features a player can use. Added lanes draw and stage
## in the road plan; junction upgrades can be picked, draw signals/priority/stop lines
## and use readable names and the currency sign; traffic trials have start, stop and
## compare controls with readable queue lines.


# --- feature 1: added lane geometry, parking loss, plan stage/undo/apply ----

func _lane_profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"cr212_street"
	p.display_name = "Market Street"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.one_way = 1
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.PARALLEL
	p.parking_r = RoadProfile.Parking.PARALLEL
	p.median_type = RoadProfile.Median.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _mesh_width(mesh: ArrayMesh) -> float:
	var low := INF
	var high := -INF
	for index in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for point in vertices:
			low = minf(low, point.x)
			high = maxf(high, point.x)
	return high - low


func test_added_lane_draws_wider_kerb_and_drops_parking() -> void:
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	var net := RoadNetwork.new()
	RoadService.set_network(net)
	var profile := _lane_profile()
	var a := net.add_node(Vector3(0, 0, 0))
	var b := net.add_node(Vector3(0, 0, -120))
	var host := net.add_segment(a.id, b.id, profile)
	var before_mesh := RoadMeshBuilder.build_street(net, host, [], 0.0, 0.0, Callable(), 0.0, 0.0)
	var before_width := _mesh_width(before_mesh)
	var asphalt_index := RoadMeshBuilder.surface_index(before_mesh, RoadMeshBuilder.SURFACE_ASPHALT)
	check_true(asphalt_index >= 0, "the plain street has an asphalt surface")
	var plain_arrays := before_mesh.surface_get_arrays(asphalt_index)
	check_true(plain_arrays[Mesh.ARRAY_CUSTOM0] == null or (plain_arrays[Mesh.ARRAY_CUSTOM0] as PackedFloat32Array).is_empty(),
		"the committed street look keeps its legacy vertex layout")
	var slots_before := RoadMeshBuilder.parking_slots(host, [], 1, 0.0, 0.0, net)
	check_true(slots_before.size() > 3, "the right kerb starts with parking bays")
	var plan := RoadLaneEdit.plan(net, host.id, {"start_m": 12.0, "end_m": 102.0, "side": 1, "arrival": "continue", "accept_parking_loss": true})
	check_true(bool(plan.get("ok", false)), "a lane plan exists on the right side")
	check_true(bool(RoadLaneEdit.apply_plan(net, plan).get("ok", false)), "the lane applies to the road")
	check_true(RoadMeshBuilder.has_lane_edits(host), "the road reports lane edits")
	var metrics := RoadMeshBuilder.lane_metrics(profile, host.lane_edits)
	check_true(bool(metrics["draws"]), "lane metrics say the lane draws")
	check_true(float(metrics["widen_r"]) > 0.2, "the right kerb moves outward past the old parking strip")
	check_almost(float(metrics["wide_total"]), float(metrics["base_total"]) + float(metrics["widen_r"]) + float(metrics["widen_l"]), 0.001, "wide total includes the added width")
	var after_mesh := RoadMeshBuilder.build_street(net, host, [], 0.0, 0.0, Callable(), 0.0, 0.0)
	check_true(_mesh_width(after_mesh) > before_width + 0.2, "the drawn road is wider than the plain street")
	var laned_index := RoadMeshBuilder.surface_index(after_mesh, RoadMeshBuilder.SURFACE_ASPHALT)
	check_true(laned_index >= 0, "the laned street has asphalt")
	var laned_arrays := after_mesh.surface_get_arrays(laned_index)
	check_true(laned_arrays[Mesh.ARRAY_CUSTOM0] != null, "the laned street carries lane widths per vertex")
	var customs: PackedFloat32Array = laned_arrays[Mesh.ARRAY_CUSTOM0]
	var widest := 0.0
	for i in range(0, customs.size() - 3, 4):
		widest = maxf(widest, maxf(absf(customs[i]), absf(customs[i + 1])))
	check_true(widest > 0.2, "some drawn rows are widened")
	check_true(RoadMeshBuilder.surface_index(after_mesh, RoadMeshBuilder.SURFACE_MARKINGS) >= 0, "markings still draw outside the lane")
	var slots_after := RoadMeshBuilder.parking_slots(host, [], 1, 0.0, 0.0, net)
	check_true(slots_after.size() < slots_before.size(), "bays under the new lane are lost")
	for centre in slots_after:
		var overlaps := centre + 3.0 > 12.0 and centre - 3.0 < 102.0
		check_false(overlaps, "a kept bay never sits inside the lane rows")
	# The shader owns the lane painting uniforms.
	var shader_text := FileAccess.get_file_as_string("res://systems/roads/road_surface.gdshader")
	check_true(shader_text.contains("uniform int lane_edits") and shader_text.contains("v_lane"), "the road shader draws added lanes")
	# Saves and loads keep the lane rows.
	var saved := net.save_state()
	var loaded := RoadNetwork.new()
	check_eq(loaded.load_state(saved), OK, "the laned street reloads from a save")
	check_eq(loaded.get_segment(host.id).lane_edits.size(), host.lane_edits.size(), "reload keeps the lane rows")
	var state := net.capture_state()
	var copy := RoadNetwork.new()
	copy.apply_state(state)
	check_eq(copy.get_segment(host.id).lane_edits.size(), host.lane_edits.size(), "snapshot copy keeps the lane rows")
	loaded.free()
	copy.free()
	RoadService.set_network(null)
	net.free()


func test_lane_stages_in_road_plan_with_undo_and_apply() -> void:
	CommandStack.clear()
	EconomyManager.reset(50000000)
	Ids.reset()
	GridManager.reset()
	var library := RoadProfileLibrary.new(false)
	var net := RoadNetwork.new()
	var preview := RoadPreview.new()
	var tool := RoadTool.new()
	for node: Node in [net, preview, tool]:
		get_tree_root().add_child(node)
	RoadService.set_network(net)
	tool.setup(net, preview, library)
	var profile := library.get_profile(&"street")
	var a := net.add_node(Vector3(-60, 0, 0))
	var b := net.add_node(Vector3(60, 0, 0))
	var host := net.add_segment(a.id, b.id, profile)
	tool.deactivate()
	ToolService.activate_tool(tool)
	check_true(ToolService.road_plan_active(), "the road plan is open")
	var balance_before := EconomyManager.get_balance_cents()
	var lane_params := {"start_m": 16.0, "end_m": 104.0, "side": 1, "arrival": "continue", "accept_parking_loss": true}
	var plan := RoadLaneEdit.plan(net, host.id, lane_params)
	check_true(bool(plan.get("ok", false)), "a lane plan fits the street")
	var price := int(plan.get("price_cents", 0))
	check_true(price > 0, "the lane has a price")
	# Accepting the lane while planning stages it instead of touching the district.
	ToolService.road_lane_begin(host.id, lane_params)
	check_true(ToolService.road_lane_active(), "the lane session is open")
	check_true(ToolService.road_lane_commit(), "Accept stages the lane into the plan")
	check_false(ToolService.road_lane_active(), "the lane session closes after staging")
	var snap := ToolService.road_plan_snapshot()
	check_true(bool(snap.get("dirty", false)), "the road plan is dirty")
	check_eq(int(snap.get("cost_cents", 0)), price, "the plan total includes the lane price")
	var items: Array = snap.get("items", [])
	check_true(not items.is_empty() and str((items[items.size() - 1] as Dictionary).get("kind", "")) == "lane", "the lane is a plan item")
	check_false((items[items.size() - 1] as Dictionary).has("length_m") and float((items[items.size() - 1] as Dictionary).get("length_m", 0.0)) > 0.0, "a lane item is not a road span")
	var view := RoadPlanHud.build_view(snap)
	check_true(str(view.get("local_detail", "")).contains("Added lane"), "the plan panel names the added lane")
	check_true(str(view.get("whole_summary", "")).contains("Added lane"), "the plan summary names the added lane")
	check_true(host.lane_edits.is_empty(), "nothing is built before Apply")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "nothing is charged before Apply")
	check_eq(tool._graph.get_segment(host.id).lane_edits.size(), 3, "the draft graph carries the lane rows")
	# Undo takes the lane step back; redo restores it.
	check_true(ToolService.road_plan_intent(&"undo"), "Undo steps the lane back inside the plan")
	check_eq(tool._graph.get_segment(host.id).lane_edits.size(), 0, "the draft graph no longer has the lane")
	check_false(bool(ToolService.road_plan_snapshot().get("dirty", true)), "the plan is clean after undo")
	check_true(ToolService.road_plan_intent(&"redo"), "Redo brings the lane back")
	check_eq(tool._graph.get_segment(host.id).lane_edits.size(), 3, "the draft graph has the lane again")
	# Apply builds and charges once.
	check_true(ToolService.road_plan_intent(&"apply"), "Apply builds the lane with the plan")
	check_false(ToolService.road_plan_active(), "Apply closes the plan")
	check_eq(net.get_segment(host.id).lane_edits.size(), 3, "the district road now has the lane rows")
	check_eq(EconomyManager.get_balance_cents(), balance_before - price, "the lane is charged once")
	check_true(CommandStack.can_undo(), "the applied lane is one undoable change")
	check_true(CommandStack.undo(), "district Undo reverts the lane")
	check_eq(net.get_segment(host.id).lane_edits.size(), 0, "Undo removes the lane rows")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "Undo refunds the lane")
	check_true(CommandStack.redo(), "district Redo restores the lane")
	check_eq(net.get_segment(host.id).lane_edits.size(), 3, "the lane is back")
	check_eq(EconomyManager.get_balance_cents(), balance_before - price, "Redo charges it again")
	tool.deactivate()
	ToolService.deactivate()
	CommandStack.clear()
	RoadService.set_network(null)
	for node: Node in [tool, preview, net]:
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.free()


func test_asphalt_mask_keeps_lane_custom_stream_and_materials() -> void:
	# CR-212: clipping a lane-edited surface must keep its CUSTOM0 stream and its
	# material; without the format flag the surface is rejected and materials shift.
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-5, 0, -5), Vector3(5, 0, -5), Vector3(5, 0, 5),
		Vector3(-5, 0, -5), Vector3(5, 0, 5), Vector3(-5, 0, 5),
	])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([
		Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP,
	])
	arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array([
		1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0,
		1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0,
	])
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	mesh.surface_set_name(0, RoadMeshBuilder.SURFACE_SIDEWALK)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.6, 0.6, 0.62)
	mesh.surface_set_material(0, material)
	var mask := RoadAsphaltMask.new()
	var quad := PackedVector2Array([Vector2(1, -20), Vector2(20, -20), Vector2(20, 20), Vector2(1, 20)])
	mask.add(quad, 0.0, &"other")
	if mask._polygons.is_empty():
		quad.reverse()
		mask.add(quad, 0.0, &"other")
	check_false(mask._polygons.is_empty(), "the mask holds a clip polygon")
	var clipped := mask.clip_mesh(mesh, [RoadMeshBuilder.SURFACE_SIDEWALK], [])
	check_ne(clipped, mesh, "the overlapping sidewalk surface is rebuilt")
	check_eq(clipped.get_surface_count(), 1, "the clipped mesh keeps its surface count")
	if clipped.get_surface_count() == 1:
		check_eq(clipped.surface_get_name(0), RoadMeshBuilder.SURFACE_SIDEWALK, "the clipped surface keeps its name")
		check_true(clipped.surface_get_material(0) == material, "the clipped surface keeps its material")
		var cut := clipped.surface_get_arrays(0)
		check_true(cut[Mesh.ARRAY_CUSTOM0] != null and not (cut[Mesh.ARRAY_CUSTOM0] as PackedFloat32Array).is_empty(), "the clipped surface keeps CUSTOM0")
		var vertex_count := (cut[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var customs: PackedFloat32Array = cut[Mesh.ARRAY_CUSTOM0] if cut[Mesh.ARRAY_CUSTOM0] != null else PackedFloat32Array()
		check_eq(customs.size(), vertex_count * 4, "CUSTOM0 stays four floats per vertex after clipping")
		var widest := 0.0
		for i in range(0, customs.size(), 4):
			widest = maxf(widest, customs[i])
		check_true(widest > 0.3 and widest <= 1.0, "clipped lane widths interpolate between the corner values")


# --- feature 2: junction upgrades render, names and picker ------------------

func _junction_profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"cr212_junction"
	p.display_name = "Market Street"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _junction_network(arms: int = 4) -> Dictionary:
	var net := RoadNetwork.new()
	var center := net.add_node(Vector3.ZERO)
	var offsets := [Vector3(-60, 0, 0), Vector3(60, 0, 0), Vector3(0, 0, 60), Vector3(0, 0, -60)]
	var segments: Array[RoadSegment] = []
	for i in arms:
		var other := net.add_node(offsets[i])
		segments.append(net.add_segment(center.id, other.id, _junction_profile()))
	return {"net": net, "center": center, "segments": segments}


func _colour_is(got: Color, want: Color) -> bool:
	# Mesh vertex colours are stored as 8-bit channels, so compare with a small tolerance.
	return absf(got.r - want.r) < 0.02 and absf(got.g - want.g) < 0.02 and absf(got.b - want.b) < 0.02


func _upgrade_vertices(mesh: ArrayMesh) -> Array:
	var index := -1
	if index < 0:
		for i in mesh.get_surface_count():
			if mesh.surface_get_name(i) == RoadIntersectionBuilder.SURFACE_UPGRADE:
				index = i
				break
	if index < 0:
		return []
	var arrays := mesh.surface_get_arrays(index)
	return [arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_COLOR]]


func test_junction_upgrades_draw_signals_priority_stop_lines_and_ring() -> void:
	var fixture := _junction_network(4)
	var net: RoadNetwork = fixture["net"]
	var center: RoadNode = fixture["center"]
	var incident: Array[RoadSegment] = []
	for raw in center.segment_ids:
		incident.append(net.get_segment(raw))
	var plain := RoadIntersectionBuilder.build(center, incident, Callable())
	check_true(bool(plain.get("ok", false)), "the automatic junction builds")
	check_eq(_upgrade_vertices(plain["mesh"] as ArrayMesh).size(), 0, "an automatic junction draws no upgrade, so the default look is unchanged")
	for preset in ["signal", "priority", "roundabout"]:
		center.junction = {}
		var plan := RoadJunctionEdit.plan(net, center.id, {"preset": preset})
		check_true(bool(plan.get("ok", false)) and not bool(plan.get("blocked", true)), "%s plan is valid" % preset)
		var applied := RoadJunctionEdit.apply_plan(net, plan)
		check_true(bool(applied.get("ok", false)), "%s applies to the junction" % preset)
		var node := net.get_road_node(center.id)
		var arms: Array[RoadSegment] = []
		for raw in node.segment_ids:
			arms.append(net.get_segment(raw))
		var built := RoadIntersectionBuilder.build(node, arms, Callable())
		check_true(bool(built.get("ok", false)), "%s junction builds" % preset)
		var mesh: ArrayMesh = built["mesh"]
		var upgrade := _upgrade_vertices(mesh)
		check_eq(upgrade.size(), 2, "%s draws an upgrade surface" % preset)
		var vertices: PackedVector3Array = upgrade[0]
		var colors: PackedColorArray = upgrade[1]
		check_true(vertices.size() > 20, "%s upgrade has geometry" % preset)
		check_eq(colors.size(), vertices.size(), "%s geometry carries vertex colours" % preset)
		var base_y := float(built.get("surface_y", 0.0))
		var top := -INF
		for point in vertices:
			top = maxf(top, point.y)
		if preset == "signal":
			check_true(top > base_y + 3.4, "signals rise above the slab on poles")
			var reds := 0
			var greens := 0
			for color in colors:
				if color.r > 0.7 and color.g < 0.35 and color.b < 0.3:
					reds += 1
				if color.g > 0.65 and color.r < 0.35 and color.b < 0.5:
					greens += 1
			check_true(reds > 0 and greens > 0, "signal heads show red and green lights")
			# Reload keeps the junction record.
			var saved := net.save_state()
			var loaded := RoadNetwork.new()
			check_eq(loaded.load_state(saved), OK, "signal junction reloads")
			check_eq(str(loaded.get_road_node(center.id).junction.get("preset", "")), "signal", "reload keeps the signal preset")
			loaded.free()
		elif preset == "priority":
			check_true(top <= base_y + 0.3, "priority paint is flat on the slab")
			check_true(vertices.size() >= 24, "priority draws stop bars, yield triangles and a main-road diamond")
		else:
			check_true(top <= base_y + 0.3, "roundabout paint is flat on the slab")
			var radius := float(plan.get("ring_radius_m", 9.0))
			var on_ring := 0
			for point in vertices:
				var distance := Vector2(point.x - node.position.x, point.z - node.position.z).length()
				if absf(distance - radius) < 0.35:
					on_ring += 1
			check_true(on_ring > 8, "roundabout paints a ring line at its ring radius")
			var island := 0
			var kerb := 0
			var island_far := 0.0
			for i in vertices.size():
				var point := vertices[i]
				var distance := Vector2(point.x - node.position.x, point.z - node.position.z).length()
				if _colour_is(colors[i], RoadIntersectionBuilder.UPGRADE_ISLAND):
					island += 1
					island_far = maxf(island_far, distance)
				elif _colour_is(colors[i], RoadIntersectionBuilder.UPGRADE_ISLAND_KERB):
					kerb += 1
			check_true(island > 24 and island_far > 3.0 and island_far < radius - 0.5, "roundabout paints a grass centre inside the ring")
			check_true(kerb > 8, "roundabout paints a paved kerb ring around the island")
	RoadService.set_network(null)
	net.free()


func _collect_visible_text(root: Node) -> Array[String]:
	var out: Array[String] = []
	for node in root.find_children("*", "Label", true, false):
		out.append((node as Label).text)
	for node in root.find_children("*", "Button", true, false):
		out.append((node as Button).text)
	return out


func test_junction_overlay_reads_names_currency_and_opens_from_map_pick() -> void:
	ToolService.road_junction_intent(&"cancel")
	ToolService.road_trial_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	var fixture := _junction_network(4)
	var net: RoadNetwork = fixture["net"]
	var center: RoadNode = fixture["center"]
	RoadService.set_network(net)
	var overlay := JunctionOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.set_world_projection(func(world: Vector3) -> Vector2: return Vector2(world.x * 4.0 + 640.0, world.z * 4.0 + 360.0))
	# Landscape > Roads names both new entry tiles.
	var landscape := FlyoutContent.tree_for(&"landscape", {})
	var roads: Array = []
	for category in landscape:
		if str((category as Dictionary).get("id", "")) == "roads":
			roads = (category as Dictionary).get("items", [])
	var actions: Array[String] = []
	for raw in roads:
		actions.append(str((raw as Dictionary).get("action", "")))
	check_true(actions.has("launch:road_junction"), "Landscape > Roads offers a junction upgrade tile")
	check_true(actions.has("launch:road_trial"), "Landscape > Roads offers a traffic test tile")
	# Picker markers: readable labels, real click opens the panel.
	check_true(overlay.begin_pick(), "the map picker lists junctions")
	check_true(overlay.visible and overlay.is_picking(), "the overlay shows while picking")
	var markers := overlay.get_pick_markers()
	check_eq(markers.size(), 1, "one three-or-more-road junction is pickable")
	if not markers.is_empty():
		var marker: Dictionary = markers[0]
		check_true(str(marker["label"]).contains("roads") and not str(marker["label"]).contains(str(center.id)), "the marker label is readable and has no id")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = marker["screen"] as Vector2
		click.global_position = click.position
		overlay._input(click)
	check_false(overlay.is_picking(), "the click leaves picker mode")
	check_true(ToolService.road_junction_active(), "the clicked junction opens its upgrade panel")
	ToolService.road_junction_intent(&"signal")
	overlay.refresh()
	var snap := ToolService.road_junction_snapshot()
	var arm_ids: Array = snap.get("arm_ids", [])
	check_true(arm_ids.size() == 4, "four arms are planned")
	var main_label := overlay.find_child("MainRoadLabel", true, false) as Label
	var yield_label := overlay.find_child("YieldLabel", true, false) as Label
	check_true(main_label != null and main_label.text.begins_with("Main road:"), "main road is labelled")
	check_true(main_label != null and main_label.text.contains("arm"), "main road uses a compass name")
	check_true(yield_label != null and yield_label.text.begins_with("Yield:"), "yielding arms are labelled")
	var cost_label := overlay.find_child("JunctionCost", true, false) as Label
	check_true(cost_label != null and cost_label.text == "Cost: %s" % EconomyManager.format_cents(int(snap.get("price_cents", 0))), "price uses the district currency sign")
	check_true(cost_label != null and cost_label.text.contains(EconomyManager.CURRENCY_GLYPH), "the price prints a currency sign")
	var title := overlay.find_child("JunctionTitle", true, false) as Label
	check_true(title != null and not title.text.contains(str(center.id)), "title has no junction id")
	var texts := _collect_visible_text(overlay)
	for arm_id in arm_ids:
		for text in texts:
			check_false(text.contains(str(arm_id)), "no visible text prints a raw arm id: %s" % text)
	# Conflicts are translated to arm names.
	var bad := [{"id": "phase_bad", "green": ["%s>%s" % [str(arm_ids[0]), str(arm_ids[1])], "%s>%s" % [str(arm_ids[0]), str(arm_ids[2])]]}]
	ToolService.road_junction_update({"phases": bad})
	overlay.refresh()
	var warning := overlay.find_child("ConflictWarning", true, false) as Label
	check_true(warning != null and warning.visible and warning.text.contains("Conflict"), "conflict warning is visible")
	for arm_id in arm_ids:
		check_false(warning != null and warning.text.contains(str(arm_id)), "the conflict warning names arms, not ids")
	check_true(warning != null and warning.text.contains("arm"), "the conflict warning uses compass arm names")
	# Apply the upgrade and check it draws in the rebuilt mesh, then reload.
	ToolService.road_junction_update({"phases": []})
	overlay.refresh()
	var apply_button := overlay.find_child("JunctionButton_accept", true, false) as Button
	check_true(apply_button != null and not apply_button.disabled, "a valid signal upgrade can be applied")
	if apply_button != null:
		apply_button.pressed.emit()
	check_eq(str(net.get_road_node(center.id).junction.get("preset", "")), "signal", "Apply writes the signal record on the junction")
	check_false(overlay.visible, "Apply closes the overlay")
	var saved := net.save_state()
	var loaded := RoadNetwork.new()
	check_eq(loaded.load_state(saved), OK, "the upgraded junction reloads")
	check_eq(str(loaded.get_road_node(center.id).junction.get("preset", "")), "signal", "reload keeps the upgraded junction")
	loaded.free()
	overlay.get_parent().remove_child(overlay)
	overlay.free()
	ToolService.road_junction_intent(&"cancel")
	RoadService.set_network(null)
	net.free()


func test_junction_panel_toggles_crossing_without_sidewalk_and_unblocks_upgrade() -> void:
	ToolService.road_junction_intent(&"cancel")
	ToolService.road_trial_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	var street := _lane_profile()
	var lane := _lane_profile()
	lane.profile_id = &"cr212_lane_no_walk"
	lane.display_name = "Rural Lane"
	lane.sidewalk_l = 0.0
	lane.sidewalk_r = 0.0
	lane.parking_l = RoadProfile.Parking.NONE
	lane.parking_r = RoadProfile.Parking.NONE
	lane.sanitise()
	lane.recompute_cost()
	var net := RoadNetwork.new()
	var center := net.add_node(Vector3.ZERO)
	for offset in [Vector3(-60, 0, 0), Vector3(60, 0, 0)]:
		net.add_segment(center.id, net.add_node(offset).id, street)
	net.add_segment(center.id, net.add_node(Vector3(0, 0, -60)).id, lane)
	RoadService.set_network(net)
	ToolService.road_junction_begin(center.id, {"preset": "signal"})
	var overlay := JunctionOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.refresh()
	var snap := ToolService.road_junction_snapshot()
	var reason_text := str(snap.get("reason", ""))
	check_true(bool(snap.get("blocked", false)), "a lane arm without a sidewalk blocks the preset at first")
	check_true(reason_text.contains("no sidewalk access"), "the block names the missing sidewalk")
	var cost_label := overlay.find_child("JunctionCost", true, false) as Label
	check_true(cost_label != null and cost_label.text.begins_with("Crossing ") and cost_label.text.contains("arm"), "the cost line becomes a readable crossing reason")
	check_false(cost_label != null and (cost_label.text.contains("cross:") or cost_label.text.contains("crossing crossing")), "the block reason no longer repeats a raw crossing id")
	for arm_id in snap.get("arm_ids", []):
		check_false(cost_label != null and cost_label.text.contains(str(arm_id)), "the block reason has no raw arm id")
	var apply_button := overlay.find_child("JunctionButton_accept", true, false) as Button
	check_true(apply_button != null and apply_button.disabled, "Apply is disabled while the crossing blocks")
	var crossings: Array = overlay.find_children("Crossing_*", "Button", true, false)
	check_eq(crossings.size(), 2, "both perpendicular crossings have a toggle button")
	for raw in crossings:
		var button := raw as Button
		check_true(button != null and button.text.begins_with("Crossing ") and button.text.contains("arm"), "a crossing toggle names its two arms")
		check_true(button != null and not button.text.contains("cross:"), "a crossing toggle prints no raw crossing id")
	var toggled := 0
	for attempt in 4:
		var pressed_one := false
		for raw in overlay.find_children("Crossing_*", "Button", true, false):
			var button := raw as Button
			if button != null and button.text.contains(": On") and button.text.contains("no sidewalk"):
				button.pressed.emit()
				toggled += 1
				pressed_one = true
				break
		if not pressed_one:
			break
	check_eq(toggled, 2, "the two crossings with a sidewalk-less arm can be turned off by click")
	apply_button = overlay.find_child("JunctionButton_accept", true, false) as Button
	check_true(apply_button != null and not apply_button.disabled, "turning those crossings off unblocks Apply")
	cost_label = overlay.find_child("JunctionCost", true, false) as Label
	check_true(cost_label != null and cost_label.text.begins_with("Cost: ") and cost_label.text.contains(EconomyManager.CURRENCY_GLYPH), "the price returns with the currency sign")
	if apply_button != null:
		apply_button.pressed.emit()
	check_eq(str(net.get_road_node(center.id).junction.get("preset", "")), "signal", "the signal upgrade applies after the crossing toggle")
	check_false(overlay.visible, "Apply closes the panel")
	overlay.get_parent().remove_child(overlay)
	overlay.free()
	ToolService.road_junction_intent(&"cancel")
	RoadService.set_network(null)
	net.free()


# --- feature 3: traffic trial start, stop, compare and readable queues ------

func test_trial_panel_controls_compare_and_readable_queues() -> void:
	ToolService.road_junction_intent(&"cancel")
	ToolService.road_trial_intent(&"cancel")
	CommandStack.clear()
	EconomyManager.reset(50000000)
	Ids.reset()
	GridManager.reset()
	var fixture := _junction_network(4)
	var net: RoadNetwork = fixture["net"]
	var center: RoadNode = fixture["center"]
	RoadService.set_network(net)
	# Give one arm a junction record so the model's queue cause contains an id.
	var arm := net.get_segment(center.segment_ids[0])
	var end_node := net.get_road_node(arm.end_node_id)
	end_node.junction = {"preset": "signal", "priority_arm": str(arm.id)}
	var overlay := TrafficTrialOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.set_projection(func(world: Vector3) -> Vector2: return Vector2(world.x * 4.0 + 640.0, world.z * 4.0 + 360.0))
	# Open it the way the flyout tile does.
	overlay.open_panel()
	check_true(overlay.visible and overlay.is_panel_open(), "the traffic test panel opens with no trial")
	var start_button := overlay.find_child("TrialButton_start", true, false) as Button
	var stop_button := overlay.find_child("TrialButton_stop", true, false) as Button
	var compare_button := overlay.find_child("TrialButton_compare", true, false) as Button
	var fast_button := overlay.find_child("TrialButton_fast", true, false) as Button
	var replay_button := overlay.find_child("TrialButton_replay", true, false) as Button
	var close_button := overlay.find_child("TrialButton_close", true, false) as Button
	check_true(start_button != null and not start_button.disabled, "Start is available")
	check_true(stop_button != null and stop_button.disabled, "Stop is disabled before a test runs")
	check_true(compare_button != null and compare_button.disabled, "Compare is disabled before a test runs")
	# Start measures the current district through ToolService.road_trial_begin.
	start_button.pressed.emit()
	check_true(ToolService.road_trial_active(), "Start calls road_trial_begin")
	check_true(stop_button != null and not stop_button.disabled, "Stop is enabled while running")
	check_true(start_button.disabled, "Start is disabled while running")
	var status := overlay.find_child("TrialStatus", true, false) as Label
	check_true(status != null and status.text.begins_with("Running"), "the panel says the test is running")
	check_false(status != null and status.text.contains("sample_peak"), "the schedule source is in words")
	var queues_label := overlay.find_child("TrialQueues", true, false) as Label
	check_true(queues_label != null and not queues_label.text.is_empty(), "the panel lists the measured queues")
	var raw_bits: Array[String] = [str(center.id)]
	for node in net.get_nodes():
		raw_bits.append(str(node.id))
	for segment in net.get_segments():
		raw_bits.append(str(segment.id))
	for bit in raw_bits:
		check_false(queues_label != null and queues_label.text.contains(bit), "queue text never prints a raw id: %s" % bit)
	check_true(queues_label != null and (queues_label.text.contains("Street") or queues_label.text.contains("Road segment")), "queue text names the road")
	# Compare shows before and after lines and can be toggled.
	var compare_label := overlay.find_child("TrialCompare", true, false) as Label
	check_true(compare_label != null and compare_label.visible and compare_label.text.contains("Before:") and compare_label.text.contains("After:") and compare_label.text.contains("Change:"), "Compare shows before, after and change")
	if compare_button != null:
		compare_button.button_pressed = false
		compare_button.pressed.emit()
	check_true(compare_label != null and not compare_label.visible, "Compare can be turned off")
	if compare_button != null:
		compare_button.button_pressed = true
		compare_button.pressed.emit()
	check_true(compare_label != null and compare_label.visible and compare_label.text.contains("Change:"), "Compare can be turned back on")
	# Fast toggles playback speed; Replay restarts progress.
	if fast_button != null:
		fast_button.pressed.emit()
	check_almost(float(ToolService.road_trial_snapshot().get("playback_speed", 0.0)), 8.0, 0.001, "Fast switches playback to 8x")
	overlay.advance(2.0)
	check_true(overlay.get_progress() > 1.0, "playback advances")
	if replay_button != null:
		replay_button.pressed.emit()
	check_almost(overlay.get_progress(), 0.0, 0.001, "Replay restarts at zero")
	# Stop clears markers and returns to the idle panel.
	stop_button.pressed.emit()
	check_false(ToolService.road_trial_active(), "Stop calls road_trial_intent(cancel)")
	check_true(overlay.visible and overlay.is_panel_open(), "the panel stays open after Stop")
	check_true(overlay.get_queues().is_empty() and overlay.get_samples().is_empty(), "Stop clears markers and queues")
	check_true(start_button != null and not start_button.disabled, "Start is available again after Stop")
	# Close puts the panel away.
	if close_button != null:
		close_button.pressed.emit()
	check_false(overlay.visible or overlay.is_panel_open(), "Close puts the panel away")
	overlay.get_parent().remove_child(overlay)
	overlay.free()
	RoadService.set_network(null)
	net.free()


func test_trial_tests_open_draft_and_applies_junction_upgrade() -> void:
	ToolService.road_junction_intent(&"cancel")
	ToolService.road_trial_intent(&"cancel")
	CommandStack.clear()
	EconomyManager.reset(50000000)
	Ids.reset()
	GridManager.reset()
	var fixture := _junction_network(4)
	var net: RoadNetwork = fixture["net"]
	var center: RoadNode = fixture["center"]
	RoadService.set_network(net)
	ToolService.road_junction_begin(center.id, {"preset": "signal"})
	check_true(ToolService.road_junction_active(), "a junction draft is open")
	var overlay := TrafficTrialOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.open_panel()
	var start_button := overlay.find_child("TrialButton_start", true, false) as Button
	start_button.pressed.emit()
	var snap := ToolService.road_trial_snapshot()
	check_true(bool(snap.get("active", false)), "the trial measures the open draft")
	check_eq(str(snap.get("draft_kind", "")), "junction", "the draft is a junction upgrade")
	var status := overlay.find_child("TrialStatus", true, false) as Label
	check_true(status != null and status.text.contains("junction upgrade draft"), "the panel names the junction draft")
	var apply_button := overlay.find_child("TrialButton_apply", true, false) as Button
	check_true(apply_button != null and apply_button.visible == bool(snap.get("can_apply", false)), "Apply draft follows the measured draft")
	var compare := overlay.find_child("TrialCompare", true, false) as Label
	check_true(compare != null and compare.text.contains("Before:") and compare.text.contains("After:"), "the draft comparison is shown")
	check_eq(str(net.get_road_node(center.id).junction.get("preset", "")), "", "the draft is not built before Apply")
	if apply_button != null and apply_button.visible:
		apply_button.pressed.emit()
		check_eq(str(net.get_road_node(center.id).junction.get("preset", "")), "signal", "Apply draft builds the junction upgrade")
	ToolService.road_trial_intent(&"cancel")
	ToolService.road_junction_intent(&"cancel")
	overlay.get_parent().remove_child(overlay)
	overlay.free()
	RoadService.set_network(null)
	net.free()
