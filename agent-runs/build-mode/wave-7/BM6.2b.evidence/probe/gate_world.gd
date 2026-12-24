# BM7.4's world.gd; only Site._place is Site.place now, and side ends with three pictures of the steps.
extends "res://agent-runs/build-mode/wave-7/BM6.2b.evidence/probe/people.gd"
## A porch and a deck in the living district: path to the steps, its door automatic, changed
## and locked, a fence and gate beside the deck, people, moving with links. world.gd <seed>

const Edits := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEdits.gd")
const Site := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")
const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")


## Click-place `preset` on the wall `dir` of the plan, `at` metres along.
func put(plan: BlockPlan, preset: StringName, dir: int, at: float, values := {}) -> int:
	var why := []
	var made: Array[int] = []
	var frame := plan.frame_of(1)
	var line: float = Edits.Rules.wall_line(frame, dir)
	var spot := Vector3(at, 1.2, line) if dir % 2 == 0 else Vector3(line, 1.2, at)
	var best := Vector3i.ZERO
	var near := INF
	for cell: Vector3i in plan.cells:
		var far := absf((plan.rect_of(cell.x, cell.z).get_center() - Vector2(spot.x, spot.z))[dir % 2])
		if cell.y == int(values.get("level", 0)) and plan.exposed(cell, dir) and far < near:
			near = far
			best = cell
	check(Edits.add(plan, preset, {"kind": &"block", "cell": best, "dir": dir, "point": spot}, Rect2(), why, made), "%s %s" % [preset, why])
	for key: String in values:
		if key != "level":
			Edits.set_values(plan, made[0], {key: values[key]})
	return made[0]


func shapes(house: BuildingInstance) -> Dictionary:
	return Site.outlines(house.blueprint, house.transform)


func run() -> void:
	rng.seed = int(arg(1, "5"))
	await setup(Rect2(-90, -90, 180, 170), Vector2(24, 36), 2_000_000_000)
	var lot: ZoneParcel = null
	for item in lots():
		if lot == null or item.get_centroid().length() < lot.get_centroid().length():
			lot = item
	print("INFO lot ", lot.get_centroid(), " faces ", lot.frontage_dir)
	if arg(2) == "side": # the ground falls towards the street; steps at the porch's side
		var canvas: TerrainCanvas = TerrainService.get_canvas()
		var size := canvas.get_resolution()
		var values := PackedFloat32Array()
		values.resize(size * size)
		for i in values.size():
			var at := canvas.pixel_to_world(i % size, i / size)
			values[i] = canvas.get_height_at(at.x, at.y) + 4.0 - clampf(lot.frontage_dir.dot(at - lot.get_centroid()) * 0.09, -4.0, 4.0)
		canvas.set_height_region(Rect2i(0, 0, size, size), values)
		canvas.flush_all()
		await frames(60)
	var plan := design("House", [[Rect2(0, 0, 11, 7), 0, 2, {"roof": "gable"}]])
	Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
	plan.rebuild_cells()
	var porch := put(plan, &"porch_covered", 0, 5.5, {"width_m": 6.0, "depth_m": 2.0, "lift_m": 0.14}.merged({"connection_side": "start"} if arg(2) == "side" else {}))
	var deck := put(plan, &"deck_raised", 2, 5.5, {"width_m": 7.0, "depth_m": 3.0})
	var house := build_on(lot, plan)
	for other in lots().filter(func(one: ZoneParcel) -> bool: return one != lot).slice(0, 24):
		build_on(other, custom(_refusals + lots().size()))
	await calm()
	var standing := BlockPlan.from_dict(house.blueprint.blocks)
	print("INFO porch %s | deck access %s" % [standing.platform(porch)["access"].get("kind"), standing.platform(deck)["access"].get("kind")])
	print("INFO doors of the house ", PathDoors.of(house))
	print("INFO access ", standing.platform(porch)["access"])
	if arg(2) == "side":
		await walkers(house, porch, deck)
		var foot: Vector2 = PathDoors.of(house)[0]["at"]
		for turn: float in [20.0, 110.0, 200.0]:
			rig.set_view(ground(foot.x, foot.y), turn, 30.0, 9.0)
			await frames(30)
			await shot("s_steps%d" % int(turn))
		print("RESULT side faults %d" % _bad)
		return
	GameState.set_mode(GameState.Mode.BUILD)
	var out := lot.frontage_dir
	var side := out.orthogonal()
	var rings := shapes(house)
	print("INFO rings ", rings)
	var steps_at := Vector2.ZERO
	var far := -INF
	for name: String in rings:
		if int(name.get_slice(":", 0)) == porch:
			for p: Vector2 in rings[name]:
				far = maxf(far, p.dot(out))
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z)
	var line_out := far - middle.dot(out)
	steps_at = middle + out * line_out
	var ahead := steps_at
	while Geometry2D.is_point_in_polygon(ahead, lot.get_polygon()):
		ahead += out * 0.25
	await aim(steps_at, rad_to_deg(atan2(-out.x, -out.y)) + 180.0, 40.0, 22.0)
	await shot("w_garden")
	await open_book()
	await act(&"path_pick:brick")
	paths.set_option(&"shape", 1)
	paths.set_option(&"width", 1.3)
	paths.set_option(&"snap", false)
	await pull([ahead + out * 0.6, steps_at + out * 0.1])
	await book("path to the steps", shown)
	ToolService.deactivate()
	var rows: Array = homes_links.get_links(house.id)
	print("INFO links ", brief(rows))
	check(rows.size() == 1 and str(rows[0]["state"]) == "auto", "one automatic door behind the porch")
	await shot("w_path")
	if rows.size() > 0:
		var id := int(rows[0]["id"])
		check(homes_links.link_action(house.id, id, &"customize", {"width_m": float(rows[0]["width_m"]) + 0.3}), "changed")
		await book("changed")
		check(homes_links.link_action(house.id, id, &"lock"), "locked")
		await book("locked")
		print("INFO links ", brief(homes_links.get_links(house.id)))
	# Fence along the deck with a gate where a path goes through.
	var back := middle - out * (3.5 + 3.0 + 1.0)
	await aim(back, rad_to_deg(atan2(out.x, out.y)) + 180.0, 45.0, 24.0)
	await act(&"fence_pick:picket")
	fencer.set_option(&"snap", false)
	await pull([back - side * 7, back + side * 7])
	await book("fence by the deck", shown)
	await act(&"path_pick:brick")
	paths.set_option(&"snap", false)
	await pull([back - out * 3.0 + side * 4.5, back + out * 0.9 + side * 4.5])
	await book("path through the fence", shown)
	ToolService.deactivate()
	var fence: StringName = fences.get_fences()[0]["id"]
	print("INFO gates ", brief(fences.get_links(fence)))
	check(fences.get_links(fence).size() == 1, "a gate beside the deck")
	# A fence drawn straight through the deck.
	await act(&"fence_pick:picket")
	fencer.set_option(&"snap", false)
	var through := back + out * 2.5
	var stood: int = fences.get_fences().size()
	await pull([through - side * 7, through + side * 7], 0.0, "w_fence_through")
	print("INFO fence through the deck: built %s, notice '%s'" % [fences.get_fences().size() > stood, _last_notice])
	await shot("w_fence_after")
	if fences.get_fences().size() > stood:
		key(KEY_Z, true)
		await frames(20)
	# A path drawn straight through the deck.
	await act(&"path_pick:brick")
	paths.set_option(&"snap", false)
	var had := network.get_segments().size()
	await pull([through - side * 7, through + side * 7])
	print("INFO path through the deck: built %s, notice '%s'" % [network.get_segments().size() > had, _last_notice])
	await shot("w_path_through")
	if network.get_segments().size() > had:
		key(KEY_Z, true)
		await frames(20)
	ToolService.deactivate()
	await calm()
	await travel(1)
	await walkers(house, porch, deck)
	print("RESULT world faults %d" % _bad)


var _bad := 0


func check(ok: bool, what: String) -> void:
	_bad += 0 if ok else 1
	super(ok, what)


func walkers(house: BuildingInstance, porch: int, deck: int) -> void:
	crowd = main.find_children("*", "CrowdRenderer", true, false)[0]
	var tester: Object = Rig.new()
	service = tester._spawn_sim(24)
	var ids: Array = tester._add_walkers(service, 24)
	if EventBus.sim_tick.is_connected(service._on_sim_tick):
		EventBus.sim_tick.disconnect(service._on_sim_tick)
	crowd.set_service(service)
	var home_at := Vector2(house.transform.origin.x, house.transform.origin.z)
	var others := lane.registry.get_all().filter(func(o: BuildingInstance) -> bool: return o != house and not PathDoors.of(o).is_empty())
	for i in ids.size():
		var from: Vector2 = home_at if i % 2 == 0 else Vector2(others[i % others.size()].transform.origin.x, others[i % others.size()].transform.origin.z)
		service.get_table().set_plan_position(ids[i], from)
	crowd._slots.setup(crowd.get_max_visible())
	GameClock.set_speed(1)
	await frames(60)
	for i in ids.size():
		var to: Vector2 = home_at if i % 2 == 1 else Vector2(others[(i * 3) % others.size()].transform.origin.x, others[(i * 3) % others.size()].transform.origin.z)
		service.get_table().set_plan_position(ids[i], to)
	rig.set_view(ground(home_at.x, home_at.y), 0.0, 55.0, 30.0)
	var plan := BlockPlan.from_dict(house.blueprint.blocks)
	var at := Site.place(house.transform, house.blueprint.footprint_centroid())
	var back := at.affine_inverse()
	var last := {}
	var crossings := {}
	var under := 0
	var on := 0
	var taken := false
	for tick in 3000:
		await get_tree().process_frame
		var them := crowd._slots
		for slot in them.high_water:
			var agent := them.agent_index[slot]
			if agent < 0:
				continue
			var p := them.position[slot]
			var here := back * Vector3(p.x, 0, p.y)
			var spot := Vector2(here.x, here.z)
			for id in [porch, deck]:
				var shape := plan.platform(id)
				var inside := BlockPlan.PlatformLayout.tier_at(shape, spot) >= 0
				var tag := [agent, id]
				if last.has(tag) and last[tag][0] != inside and (last[tag][1] as Vector2).distance_to(spot) < 1.5 and them.moved[slot] > 0.0:
					# Through the opening for the steps, or through a rail?
					var way := "rail"
					for gap: Dictionary in _ways(shape):
						if (gap["at"] as Vector2).distance_to(spot) < float(gap["wide"]) * 0.5 + 0.5:
							way = gap["name"]
					var name := "%s:%s" % ["porch" if id == porch else "deck", way]
					crossings[name] = int(crossings.get(name, 0)) + 1
				last[tag] = [inside, spot]
				if inside and them.moved[slot] > 0.0:
					on += 1
					var high := crowd.get_world_position_of(agent).y - (at.origin.y + BlockPlan.PlatformLayout.tier_y(shape, 0))
					if high < -0.1:
						under += 1
					if not taken and on > 3:
						taken = true
						GameClock.set_speed(0)
						await look_at_one(agent, "w_eye_porch" + arg(2), Vector2(0.8, -1.0) if house.transform.basis.z.z > 0 else Vector2(0.8, 1.0))
						GameClock.set_speed(1)
	print("RESULT people crossing platform edges %s; on a platform %d looks, feet below the floor %d" % [crossings, on, under])
	await shot("w_people" + arg(2))


func _ways(shape: Dictionary) -> Array:
	var out := []
	var access: Dictionary = shape["access"]
	if access.has("edge"):
		out.append({"name": "steps", "at": BlockPlan.PlatformLayout.edge_point(access["edge"], access["at"]), "wide": float(access.get("width_m", 1.2))})
	for gap: Dictionary in shape.get("gaps", []):
		if gap.has("edge"):
			out.append({"name": "gap", "at": BlockPlan.PlatformLayout.edge_point(gap["edge"], gap["at"]), "wide": float(gap.get("width_m", 1.0))})
	for door: Dictionary in shape["doors"]:
		out.append({"name": "door", "at": door["at"], "wide": float(door["width"])})
	return out
