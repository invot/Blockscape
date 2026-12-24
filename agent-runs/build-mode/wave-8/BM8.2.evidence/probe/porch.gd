extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## BM8.2 integrated: a flowering vine on a porch trellis and ivy on a wall, on the real surfaces
## of BM8.1. Extend the porch, move a window, prune, resize the lattice, undo, apply, reload.


func grown() -> void:
	for i in 300:
		await frames(2)
		if not ClimberView.ensure().is_busy():
			break
	await frames(4)


func plants(under: Node) -> Array:
	var holder := under.get_node_or_null(ClimberView.HOLDER) if under != null else null
	return holder.get_children() if holder != null else []


## Everything of a drawn plant: [leaves, clusters or stems inside an opening, digest].
func facts(node: Node) -> Array:
	var out := ClimberGrowth.dress(node.bones, node.plant)
	var reach: float = node.bones["kind"]["reach"]
	var inside := 0
	for hole: Variant in node.sheet["holes"]:
		var box: PackedVector2Array = hole if hole is PackedVector2Array else PackedVector2Array([hole.position, Vector2(hole.end.x, hole.position.y), hole.end, Vector2(hole.position.x, hole.end.y)])
		for part: String in ["leaves", "blooms"]:
			var rows: PackedFloat32Array = out[part]
			for i in range(0, rows.size(), 8):
				var at := Vector2(rows[i], rows[i + 1])
				inside += int(Geometry2D.is_point_in_polygon(at, box) or ProtectionMap.edge_distance(box, at, true) < rows[i + 4] * reach - 0.002)
		for stem: Dictionary in out["stems"]:
			for point: Vector3 in stem["points"]:
				inside += int(Geometry2D.is_point_in_polygon(Vector2(point.x, point.y), box))
	return [(out["leaves"] as PackedFloat32Array).size() / 8, inside, hash([out["leaves"], out["blooms"], out["tips"]])]


func tell(text: String) -> Array:
	var all := plants(builder._model).map(facts)
	print("INFO %s: %s %s" % [text, session.plan.plants().map(func(p: Dictionary) -> Array: return [p["row"]["species"], p["spot"]["key"], p["spot"]["status"]]), all])
	for one: Array in all:
		check(one[0] > 15 and one[1] == 0, "%s: %d clusters, %d in an opening" % [text, one[0], one[1]])
	return all


func near(at: Vector2, node: Node, radius: float) -> int:
	var rows: PackedFloat32Array = ClimberGrowth.dress(node.bones, node.plant)["leaves"]
	var count := 0
	for i in range(0, rows.size(), 8):
		count += int(Vector2(rows[i], rows[i + 1]).distance_to(at) < radius)
	return count


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(90)
	check(session.request_action(&"add_attachment", {"preset": &"porch_covered"}), "a porch")
	var porch := session.selected_attachment
	session.request_action(&"set_attachment", {"key": "cover", "value": "pergola"})
	var shape := session.plan.platform(porch)
	var rect: Rect2 = shape["rects"][0]
	await view(0.45, 0.35, 16.0, Vector3(5, 1.5, 0))
	session.request_action(&"set_attachment_tool", {"preset": &"trellis_wall"})
	await frames(5)
	await click(at_plan(Vector3(rect.position.x + 0.9, float(shape["y"]), rect.position.y + 0.25)))
	await frames(20)
	var lattice := session.selected_attachment
	check(lattice != porch and session.plan.platform(lattice).get("type") == "trellis", "a trellis on the porch")
	key(KEY_ESCAPE)
	await frames(5)
	await view(0.3, 0.3, 14.0, Vector3(4, 1.5, -1))
	session.request_action(&"set_climber_tool", {"species": "clematis"})
	await frames(5)
	shape = session.plan.platform(lattice)
	var on := at_plan((shape["frame"] as Transform3D) * Vector3(0.6, 1.2, 0))
	move_to(on)
	await grown()
	await click(on)
	await frames(10)
	# One bay without a window, for the window to move to later.
	for cell: Vector3i in session.plan.cells.keys():
		if cell.y == 0 and session.plan.shows_wall(cell, 3) and session.plan.detail_at(cell, 3, session.plan.auto_door()) != &"blank":
			session._choose_at(cell, 3, &"detail", &"blank")
			break
	await view(-1.45, 0.3, 16.0, Vector3(0, 2, 3))
	var wall := GrowthSurfaces.find(session.plan.surfaces(), "wall:1:3")
	session.request_action(&"set_climber_tool", {"species": "ivy"})
	await click(at_plan(GrowthSurfaces.at(wall, Vector2((wall["size"] as Vector2).x * 0.5, 2.9))))
	key(KEY_ESCAPE)
	await grown()
	check(session.plan.climbers.size() == 2, "a clematis and an ivy")
	if session.plan.climbers.size() != 2:
		return
	var first := await_tell("planted")
	await shot("porch_1_ivy")
	await view(0.3, 0.3, 11.0, Vector3(3, 1.5, -1))
	await shot("porch_1_vine")

	# A window moves to another bay.
	var from := Vector3i(-1, 0, 0)
	var to := from
	for cell: Vector3i in session.plan.cells.keys():
		if cell.y == 0 and session.plan.shows_wall(cell, 3):
			if session.plan.detail_at(cell, 3, session.plan.auto_door()) != &"blank":
				from = cell
			else:
				to = cell
	print("INFO window from %s to %s" % [from, to])
	session._choose_at(from, 3, &"detail", &"blank")
	if to != Vector3i(-1, 0, 0):
		session._choose_at(to, 3, &"detail", &"window")
	await grown()
	var moved := await_tell("window moved")
	check(moved[1][2] != first[1][2] and moved[0][2] == first[0][2], "the ivy finds another way, the vine is not touched")
	await view(-1.45, 0.3, 16.0, Vector3(0, 2, 3))
	await shot("porch_2_window")

	# The porch grows; the vine goes along.
	var grew := ClimberView.ensure().grown
	var stood: Vector3 = plants(builder._model)[0].global_position
	session.request_action(&"set_attachment", {"id": porch, "key": "depth_m", "value": 3.4})
	await grown()
	var deeper := await_tell("deeper porch")
	# The vine can go on over the pergola, which got deeper too: that one may be worked out again.
	check(ClimberView.ensure().grown - grew <= 1, "at most the vine is grown again")
	print("INFO the vine moved %.2f m, %d plants grown again" % [stood.distance_to(plants(builder._model)[0].global_position), ClimberView.ensure().grown - grew])
	check(deeper[1][2] == moved[1][2], "the ivy is left alone")
	check(session.plan.plants()[0]["spot"]["status"] == ClimberRules.OK, "the vine goes along")

	# Prune with the mouse, then another lattice: the cut stays.
	await view(0.3, 0.3, 11.0, Vector3(3, 1.5, -1))
	session.request_action(&"set_prune_tool", {"mode": "cut", "radius_m": 0.3})
	await frames(5)
	shape = session.plan.platform(lattice)
	var frame: Transform3D = shape["frame"]
	var root: Vector2 = session.plan.plants()[0]["spot"]["root_m"]
	var spot := root + Vector2(0.1, 1.3)
	var full := near(spot, plants(builder._model)[0], 0.25)
	var before := session.plan.to_dict()
	await drag(at_plan(frame * Vector3(spot.x - 0.2, spot.y, 0)), at_plan(frame * Vector3(spot.x + 0.2, spot.y, 0)))
	await grown()
	check(full > 0 and near(spot, plants(builder._model)[0], 0.25) == 0, "pruned: %d clusters, now none" % full)
	await shot("porch_3_pruned")
	key(KEY_ESCAPE)
	await frames(5)
	var pruned := await_tell("pruned")
	var low := session.plan.to_dict()
	session.request_action(&"set_attachment", {"id": lattice, "values": {"width_m": 2.6, "pattern": "diagonal"}})
	await grown()
	await_tell("wider lattice")
	root = session.plan.plants()[0]["spot"]["root_m"]
	check(near(root + Vector2(0.1, 1.3), plants(builder._model)[0], 0.25) == 0, "the cut stays on the wider lattice")
	await shot("porch_4_lattice")
	key(KEY_Z, true)
	await grown()
	check(session.plan.to_dict() == low and plants(builder._model).map(facts) == pruned, "undo: the old lattice and the same leaves")
	key(KEY_Z, true)
	await grown()
	check(session.plan.to_dict() == before and near(spot, plants(builder._model)[0], 0.25) == full, "undo: the pruned part is back")
	key(KEY_Y, true)
	await grown()

	# Apply, reload.
	await click(hud._primary.get_global_rect().get_center())
	await frames(60)
	await leave()
	await grown()
	var town := plants(lane.registry._planted.get(home_id, {}).get("node")).map(facts)
	check(town == pruned, "the city shows the very same plants %s" % [town])
	var middle := home().transform.origin
	await far_look(middle + Vector3.UP * 2.0, front - 0.6, 15.0, 6.0)
	await drawn()
	await shot("porch_5_city")
	check(SaveService.save_slot(&"bm82") == OK and SaveService.load_slot(&"bm82") == OK, "saved and loaded")
	await frames(90)
	await grown()
	check(plants(lane.registry._planted.get(home_id, {}).get("node")).map(facts) == pruned, "and after a reload")
	await far_look(middle + Vector3.UP * 2.0, front - 0.6, 15.0, 6.0)
	await drawn()
	await shot("porch_6_reloaded")
	print("RESULT faults %d" % faults)


func await_tell(text: String) -> Array:
	return tell(text)
