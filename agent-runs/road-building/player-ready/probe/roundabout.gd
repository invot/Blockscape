extends "res://agent-runs/road-building/player-ready/probe/player_ready.gd"
## Roundabout preset at the 4-arm sandbox junction by real mouse: build a crossroads,
## pick the junction, choose Roundabout, Apply, check the ring, island and lines draw
## on the built mesh and in pictures, and that the junction saves and loads.

const SLOT := &"roundabout_probe"


func _junction_mesh(node_id: StringName) -> MeshInstance3D:
	var roads := net.get_parent() as RoadRoot
	if roads == null:
		return null
	return roads.meshes.get_node_or_null("junction_%s" % String(node_id)) as MeshInstance3D


func _upgrade(mesh: ArrayMesh) -> Dictionary:
	if mesh == null:
		return {}
	for i in mesh.get_surface_count():
		if mesh.surface_get_name(i) == RoadIntersectionBuilder.SURFACE_UPGRADE:
			var arrays := mesh.surface_get_arrays(i)
			return {
				"vertices": arrays[Mesh.ARRAY_VERTEX],
				"colors": arrays[Mesh.ARRAY_COLOR],
				"indices": arrays[Mesh.ARRAY_INDEX],
			}
	return {}


func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.08 and absf(a.g - b.g) < 0.08 and absf(a.b - b.b) < 0.08


func _is_green(c: Color) -> bool:
	return c.g > c.r + 0.05 and c.g > c.b + 0.05


func _inspect(tag: String, network: RoadNetwork, node: RoadNode, mesh: ArrayMesh, radius: float) -> void:
	var up := _upgrade(mesh)
	check(not up.is_empty(), "%s: the junction draws a junction_upgrade surface" % tag)
	if up.is_empty():
		return
	var vertices: PackedVector3Array = up["vertices"]
	var colors: PackedColorArray = up["colors"]
	check(vertices.size() > 24 and colors.size() == vertices.size(), "%s: upgrade geometry has vertex colours (%d vertices)" % [tag, vertices.size()])
	var ah := node.position
	var on_ring := 0
	var ring_far := 0.0
	var paint := 0
	var green := 0
	var green_max := 0.0
	var kerb := 0
	var high := -INF
	var low := INF
	for i in mini(vertices.size(), colors.size()):
		var p := vertices[i]
		high = maxf(high, p.y)
		low = minf(low, p.y)
		var d := Vector2(p.x - ah.x, p.z - ah.z).length()
		var c := colors[i]
		if _near(c, RoadIntersectionBuilder.UPGRADE_PAINT):
			paint += 1
			if absf(d - radius) < 0.35:
				on_ring += 1
				ring_far = maxf(ring_far, absf(d - radius))
		if _is_green(c):
			green += 1
			green_max = maxf(green_max, d)
		elif _near(c, RoadIntersectionBuilder.UPGRADE_ISLAND_KERB):
			kerb += 1
	check(on_ring > 8 and ring_far < 0.25, "%s: the ring line draws at the %.0f m ring radius (%d vertices)" % [tag, radius, on_ring])
	check(green > 16 and green_max > 3.0 and green_max < radius - 0.2, "%s: the central island draws inside the ring (%d vertices, %.1f m)" % [tag, green, green_max])
	check(kerb > 16, "%s: the paved kerb ring draws around the island (%d vertices)" % [tag, kerb])
	var arm_marks := 0
	for raw_id in node.segment_ids:
		var segment := network.get_segment(raw_id)
		if segment == null or segment.profile == null:
			continue
		var other := segment.get_end_position() if segment.start_node_id == node.id else segment.get_start_position()
		var dir := Vector3(other.x - ah.x, 0.0, other.z - ah.z)
		if dir.length() < 0.05:
			continue
		dir = dir.normalized()
		var stop_dist := segment.profile.get_total_width() * 0.5 + float(node.junction.get("stop_line_m", 4.0))
		var found := 0
		for i in mini(vertices.size(), colors.size()):
			if not _near(colors[i], RoadIntersectionBuilder.UPGRADE_PAINT):
				continue
			var rel := Vector3(vertices[i].x - ah.x, 0.0, vertices[i].z - ah.z)
			var along := rel.dot(dir)
			var across := absf(rel.cross(dir).y)
			if along >= stop_dist + 0.1 and along <= stop_dist + 2.0 and across <= 0.8:
				found += 1
		if found >= 3:
			arm_marks += 1
	check(arm_marks == 4, "%s: a give-way line triangle draws on all 4 arms (%d)" % [tag, arm_marks])
	check(high - low < 0.15, "%s: the roundabout paint lies flat on the slab" % tag)
	print("INFO ", tag, " upgrade vertices=", vertices.size(), " paint=", paint, " ring=", on_ring,
		" give_way_arms=", arm_marks, " green=", green, " green_max=", green_max, " kerb=", kerb, " flat=", high - low)


func run() -> void:
	await begin()
	await aim(Vector2.ZERO, 0.0, 60.0, 190.0)
	await open_roads()
	await tap_road_type()
	await panel("Got it")
	check(ToolService.road_plan_active(), "the road plan opens for the crossroads")
	await _draw_road(Vector2(-62, 0), Vector2(62, 0))
	await _draw_road(Vector2(0, -44), Vector2(0, 0.6))
	await _draw_road(Vector2(0, 44), Vector2(0, 0.6))
	await go(Vector2(20, 27))
	await picture("rb_01_plan")
	var plan_snap := ToolService.road_plan_snapshot()
	print("INFO plan items ", (plan_snap.get("items", []) as Array).size(), " reason ", plan_snap.get("reason", ""))
	check(await panel("Apply"), "layout Apply by click")
	await frames(30)
	var center := net.find_node_within(Vector2.ZERO, 4.0)
	check(center != null and center.segment_ids.size() == 4, "the 4-arm sandbox junction exists: %d arms" % (center.segment_ids.size() if center != null else 0))
	if center == null or center.segment_ids.size() != 4:
		return
	await aim(Vector2.ZERO, 0.0, 60.0, 190.0)
	await go(Vector2(22, 26))
	await picture("rb_02_junction_plain")

	# Roundabout preset by real mouse on the 4-arm junction.
	check(await _open_junction_panel(), "Upgrade junction opens the picker and picks the 4-arm junction")
	var overlay: JunctionOverlay = hud.get_junction_overlay()
	check(not overlay.is_picking() and ToolService.road_junction_active(), "the 4-arm junction upgrade panel is open")
	check((ToolService.road_junction_snapshot().get("arm_ids", []) as Array).size() == 4, "the panel plans all 4 arms")
	await go(Vector2(22, 28))
	await picture("rb_03_panel_auto")
	check(await _click_named(overlay, "JunctionButton_roundabout"), "Roundabout preset by click")
	var snap := ToolService.road_junction_snapshot()
	check(str(snap.get("preset", "")) == "roundabout" and bool(snap.get("roundabout", false)), "the panel switches to Roundabout")
	check(absf(float(snap.get("ring_radius_m", 0.0)) - 9.0) < 0.001, "the compact ring radius is 9 m")
	var ring_label := overlay.find_child("RoundaboutLabel", true, false) as Label
	check(ring_label != null and ring_label.text.contains("Compact roundabout") and ring_label.text.contains("ring 9 m"), "the panel names the ring footprint (%s)" % (ring_label.text if ring_label != null else ""))
	var cost_label := overlay.find_child("JunctionCost", true, false) as Label
	print("INFO roundabout cost ", cost_label.text if cost_label != null else "")
	check(cost_label != null and cost_label.text.begins_with("Cost: ") and cost_label.text.contains(EconomyManager.CURRENCY_GLYPH), "the roundabout price uses the currency sign")
	var accept := overlay.find_child("JunctionButton_accept", true, false) as Button
	check(accept != null and not accept.disabled, "Apply upgrade is enabled for the 4-arm roundabout")
	check(bool(overlay.get_diagram().get("roundabout", false)), "the map diagram shows the roundabout draft")
	await picture("rb_04_panel_roundabout")
	var price := int(snap.get("price_cents", 0))
	var money_before := EconomyManager.get_balance_cents()
	check(await _click_named(overlay, "JunctionButton_accept"), "Apply roundabout by click")
	await frames(40)
	var node := net.get_road_node(center.id)
	check(node != null and str(node.junction.get("preset", "")) == "roundabout" and bool(node.junction.get("roundabout", false)), "the roundabout record is written on the 4-arm junction")
	check(node != null and absf(float(node.junction.get("ring_radius_m", 0.0)) - 9.0) < 0.001, "the saved ring radius is 9 m")
	check(money_before - EconomyManager.get_balance_cents() == price, "the roundabout is charged once (%d cents)" % price)
	await frames(20)
	var mi := _junction_mesh(center.id)
	check(mi != null and mi.mesh is ArrayMesh, "the 4-arm junction mesh is in the scene")
	if mi != null and mi.mesh is ArrayMesh and node != null:
		await _inspect("built", net, node, mi.mesh as ArrayMesh, 9.0)
	await aim(Vector2.ZERO, 0.0, 60.0, 190.0)
	await go(Vector2(24, 24))
	await picture("rb_05_roundabout_far")
	await aim(Vector2.ZERO, 30.0, 34.0, 46.0)
	await go(Vector2(24, 24))
	await picture("rb_06_roundabout_close")
	await aim(Vector2.ZERO, 0.0, 62.0, 44.0)
	await go(Vector2(24, 24))
	await picture("rb_07_roundabout_top")
	await aim(Vector2.ZERO, 0.0, 50.0, 30.0)
	await go(Vector2(24, 24))
	await picture("rb_08_roundabout_island_close")
	await aim(Vector2.ZERO, 0.0, 60.0, 190.0)

	# Save and load the roundabout junction in memory.
	var saved := net.save_state()
	var loaded := RoadNetwork.new()
	check(loaded.load_state(saved) == OK, "the roundabout district saves and loads into a new network")
	var ln := loaded.get_road_node(center.id)
	check(ln != null and str(ln.junction.get("preset", "")) == "roundabout" and bool(ln.junction.get("roundabout", false)) and absf(float(ln.junction.get("ring_radius_m", 0.0)) - 9.0) < 0.001, "reload keeps the roundabout record")
	if ln != null:
		var larms: Array[RoadSegment] = []
		for raw_id in ln.segment_ids:
			var seg := loaded.get_segment(raw_id)
			if seg != null:
				larms.append(seg)
		var built := RoadIntersectionBuilder.build(ln, larms, Callable())
		check(bool(built.get("ok", false)), "the reloaded roundabout junction builds")
		if bool(built.get("ok", false)):
			_inspect("reloaded", loaded, ln, built["mesh"] as ArrayMesh, 9.0)
	loaded.free()

	# Save and load the whole district through the save service.
	var save_err := SaveService.save_slot(SLOT)
	check(save_err == OK, "the district saves to a slot (%d)" % save_err)
	check(CommandStack.undo(), "district Undo removes the roundabout before the reload")
	await frames(30)
	check(str(net.get_road_node(center.id).junction.get("preset", "")) != "roundabout", "the live junction has no roundabout after Undo")
	var load_err := SaveService.load_slot(SLOT)
	check(load_err == OK, "the saved district loads from the slot (%d)" % load_err)
	await frames(60)
	net = RoadService.get_network()
	var rn := net.get_road_node(center.id) if net != null else null
	check(rn != null and str(rn.junction.get("preset", "")) == "roundabout" and bool(rn.junction.get("roundabout", false)) and absf(float(rn.junction.get("ring_radius_m", 0.0)) - 9.0) < 0.001, "the loaded district keeps the roundabout junction record")
	await frames(30)
	var rmi := _junction_mesh(center.id) if rn != null else null
	check(rmi != null and rmi.mesh is ArrayMesh, "the loaded district rebuilds the junction mesh")
	if rn != null and rmi != null and rmi.mesh is ArrayMesh:
		_inspect("district load", net, rn, rmi.mesh as ArrayMesh, 9.0)
	await aim(Vector2.ZERO, 0.0, 60.0, 190.0)
	await go(Vector2(24, 24))
	await picture("rb_09_roundabout_after_load")
	await aim(Vector2.ZERO, 30.0, 34.0, 46.0)
	await go(Vector2(24, 24))
	await picture("rb_10_roundabout_after_load_close")
	print("RESULT roundabout complete")
