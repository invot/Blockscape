extends "res://agent-runs/build-mode/wave-6/BM6.5.evidence/probe/gate.gd"
## BM6.2b in the real window. people.gd cost [old dir] [porches] | live
## cost: 300 houses with garden paths, 1,200 walkers sent about as Tier A does it;
## the committed crowd and this one in turns; what each of them walks through.
## live: the game's own crowd; a path drawn and erased with the mouse, pause, the highest speed.

const PorchEdits := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformEdits.gd")
const Rig := preload("res://tests/test_sim_tier_b.gd")
var crowd: CrowdRenderer
var service: SimService
var rng := RandomNumberGenerator.new()


func run() -> void:
	rng.seed = 5
	if arg(1) == "cost":
		await cost()
	else:
		await live()


func district(count: int, paths_too := true) -> Array[BuildingInstance]:
	await start_sandbox()
	quiet_window()
	parts()
	bind()
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	network = RoadService.get_network()
	lane.registry._bulk_load = true
	var homes: Array[BuildingInstance] = []
	for lot in lots():
		if homes.size() < count:
			var home := build_on(lot, _with_porch(custom(homes.size())) if arg(3) == "porches" and homes.size() % 4 != 1 else custom(homes.size()))
			if home != null:
				homes.append(home)
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await calm()
	if paths_too:
		var laid := 0
		for home in homes.slice(0, 60):
			if PathDoors.of(home).is_empty():
				continue
			var door: Dictionary = PathDoors.of(home)[0]
			var at: Vector2 = door["at"] + door["normal"] * 0.05
			var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([at, at + door["normal"] * 3.0]), "width": 1.2, "curved": false, "surface": &"brick", "edge": &""})
			if plan["ok"] and CommandStack.commit(RoadCommand.new(network, plan)):
				laid += 1
		print("INFO garden paths ", laid)
	await calm()
	print("INFO houses with a porch or deck %d" % homes.filter(func(h: BuildingInstance) -> bool: return not PathDoors.porches(h).is_empty()).size())
	print("INFO houses %d, with a door %d, segments %d" % [homes.size(), homes.filter(func(h: BuildingInstance) -> bool: return not PathDoors.of(h).is_empty()).size(), network.get_segments().size()])
	return homes


## A porch before the wall with the door.
func _with_porch(plan: BlockPlan) -> BlockPlan:
	var trial := plan.duplicate_plan()
	var made: Array[int] = []
	var door := trial.auto_door()
	if PorchEdits.add(trial, &"porch_covered", {"kind": &"block", "cell": Vector3i(door.x, door.y, door.z), "dir": door.w,
			"point": Vector3(trial.rect_of(door.x, door.z).get_center().x, 1.2, trial.rect_of(door.x, door.z).get_center().y)}, Rect2(), [], made):
		return trial
	return plan


func cost() -> void:
	var homes := await district(300)
	for own in main.find_children("*", "CrowdRenderer", true, false):
		own.auto_update = false
		own.visible = false
	var old := load(arg(2) + "/old_renderer.gd") as GDScript
	var tester: Object = Rig.new()
	service = tester._spawn_sim(1200)
	tester._add_walkers(service, 1200)
	var table := service.get_table()
	var spots := PackedVector2Array()
	for home in homes:
		spots.append(parcels.parcel_at(Vector2(home.transform.origin.x, home.transform.origin.z)).get_centroid())
	for agent in 1200:
		table.set_plan_position(agent, spots[agent % spots.size()])
	rig.set_view(ground(0, 0), 0.0, 60.0, 60.0)
	await frames(30)
	var crowds := {}
	for name: String in ["committed", "now"]:
		var one: Node3D = old.new() if name == "committed" else CrowdRenderer.new()
		one.auto_update = false
		one.visible = name == "now"
		main.get_node("%WorldViewport").add_child(one)
		one.setup(1200)
		one.set_service(service)
		one.set_camera(rig if rig is Camera3D else rig.find_children("*", "Camera3D", true, false)[0])
		crowds[name] = one
	var slots: CrowdProjection = crowds["now"]._slots
	var goal := {}
	var ticks := {"committed": [] as Array[float], "now": [] as Array[float]}
	var bad := {"committed": Vector3.ZERO, "now": Vector3.ZERO} # houses, asphalt, all places looked at
	var before := PackedVector2Array()
	var longest := 0.0
	var shown := 0
	var first := {}
	for tick in (600 if arg(3) == "alone" else 4000):
		# Trips start in waves, three steps of 243 m or less each.
		for agent in range(tick % 10, 1200, 10):
			if not goal.has(agent) and rng.randf() < 0.004:
				goal[agent] = spots[rng.randi() % spots.size()]
				var slot: int = slots.slot_of(agent)
				if slot >= 0:
					_start[agent] = house_at(slots.position[slot])
			if goal.has(agent):
				var plan := table.get_plan_position(agent).move_toward(goal[agent], 243.0)
				table.set_plan_position(agent, plan)
				if plan == goal[agent]:
					goal.erase(agent)
		before = slots.position.duplicate()
		var bound := slots.agent_index.duplicate()
		for name: String in (["committed", "now"] if tick % 2 == 0 else ["now", "committed"]):
			var began := Time.get_ticks_usec()
			crowds[name].sample_now()
			ticks[name].append((Time.get_ticks_usec() - began) / 1000.0)
		crowds["now"].render_now(1.0)
		for slot in slots.high_water:
			if bound[slot] >= 0 and bound[slot] == slots.agent_index[slot]:
				longest = maxf(longest, before[slot].distance_to(slots.position[slot]) - slots.walk_speed[slot] * 0.05)
		if tick % 20 == 0:
			for name: String in crowds:
				var them: Object = crowds[name]._slots
				for slot in range((tick / 20) % 5, them.high_water, 5):
					if them.agent_index[slot] >= 0 and them.moved[slot] > 0.0:
						var what := place(them.position[slot], them.agent_index[slot], them.target[slot])
						bad[name] += Vector3(int(what == "house"), int(what == "asphalt"), 1)
						if name == "now" and what != "" and not first.has([slot, what]):
							first[[slot, what]] = them.position[slot]
			await get_tree().process_frame
		if tick in [1500, 3999]:
			var all: int = ticks["now"].size()
			for name: String in ticks:
				var part: Array[float] = ticks[name].slice(all - 1400)
				print("RESULT tick to %d | %s | p50 %.2f p95 %.2f p99 %.2f max %.2f ms" % [tick, name, pct(part, 0.5), pct(part, 0.95), pct(part, 0.99), pct(part, 1.0)])
			var walking := 0
			for slot in slots.high_water:
				walking += int(slots.agent_index[slot] >= 0 and slots.moved[slot] > 0.0)
			print("INFO bound %d, walking %d, asks waiting %d" % [slots.active_count, walking, slots.routes._asks.size()])
	for name: String in bad:
		print("RESULT %s: of %d looks at walkers %d under a strange roof, %d on the asphalt away from crossings" % [name, bad[name].z, bad[name].x, bad[name].y])
	print("INFO first ", str(first).left(700))
	print("RESULT longest step beyond the pace %.4f m" % longest)
	# Editing: how long until all go by the new net, and the ticks meanwhile.
	var edits: Array[float] = []
	var others: Array[float] = []
	var revision := slots.routes.revision
	for i in 6:
		var home: BuildingInstance = homes.slice(100 + i * 10).filter(func(h: BuildingInstance) -> bool: return not PathDoors.of(h).is_empty())[0]
		var door: Dictionary = PathDoors.of(home)[0]
		var at: Vector2 = door["at"] + door["normal"] * 0.05
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([at, at + door["normal"] * 3.0]), "width": 1.2, "curved": false, "surface": &"brick", "edge": &""})
		if plan["ok"]:
			CommandStack.commit(RoadCommand.new(network, plan))
		await frames(3)
		if arg(3) == "alone":
			for k in 18:
				var began := Time.get_ticks_usec()
				crowds["committed"].sample_now()
				print("INFO committed alone, tick %d: %.1f" % [k, (Time.get_ticks_usec() - began) / 1000.0])
				await get_tree().process_frame
		var waited := 0
		while (slots.routes.revision == revision or slots._again > 0 or slots.routes.is_busy()) and waited < 600:
			var began := Time.get_ticks_usec()
			crowds["committed"].sample_now()
			others.append((Time.get_ticks_usec() - began) / 1000.0)
			began = Time.get_ticks_usec()
			crowds["now"].sample_now()
			edits.append((Time.get_ticks_usec() - began) / 1000.0)
			if edits[-1] > 4.0:
				print("INFO slow tick %d: %.1f (committed %.1f), job %s, look %d of %d, again %d %s" % [waited, edits[-1], others[-1], slots.routes._task, slots.routes._at, slots.routes._look.size(), slots._again, slots.routes.get("prof")])
			waited += 1
			await get_tree().process_frame
		revision = slots.routes.revision
		print("INFO edit %d: all walk by it after %d ticks" % [i, waited])
	print("RESULT committed, ticks after an edit | p50 %.2f p95 %.2f max %.2f ms" % [pct(others, 0.5), pct(others, 0.95), pct(others, 1.0)])
	print("RESULT ticks after an edit | p50 %.2f p95 %.2f max %.2f ms" % [pct(edits, 0.5), pct(edits, 0.95), pct(edits, 1.0)])
	await shot("above")
	rig.set_view(ground(0, 0), 20.0, 40.0, 24.0)
	await frames(20)
	crowds["now"].sample_now()
	crowds["now"].render_now(1.0)
	await frames(5)
	await shot("near")


## What a walker stands in: a house that is not his start or goal, asphalt, or nothing.
var _start := {}


func house_at(at: Vector2) -> StringName:
	for home in lane.registry.query_aabb(Rect2(at - Vector2.ONE, Vector2.ONE * 2.0)):
		for ring in Geometry2D.offset_polygon(home.get_footprint_world(), -0.1):
			if Geometry2D.is_point_in_polygon(at, ring):
				return home.id
	return &""


func place(at: Vector2, agent: int, goal_at: Vector2) -> String:
	var inside := house_at(at)
	if inside != &"":
		return "" if inside == house_at(goal_at) or _start.get(agent, &"") == inside else "house"
	var near := RoadService.nearest_segment(at, 20.0)
	if near.is_empty():
		return ""
	var segment := RoadService.get_segment(near["segment_id"])
	if segment == null or segment.profile.is_path():
		return ""
	var half := segment.get_total_width() * 0.5 - segment.get_sidewalk_width()
	if float(near["distance"]) > half - 0.1:
		return ""
	for node_id: StringName in [segment.start_node_id, segment.end_node_id]:
		var node := network.get_road_node(node_id)
		if Vector2(node.position.x, node.position.z).distance_to(at) < 16.0:
			return ""
	return "asphalt"


## The step every bound walker takes, looked at each tick by a listener of the game's own clock.
var _was := {}
var _over := 0.0
var _looks := 0
var _moving := 0
var _faults := {}
var _rested := {}


func _watch(_count: int) -> void:
	var them := crowd._slots
	for slot in them.high_water:
		var agent := them.agent_index[slot]
		if agent < 0:
			continue
		var at := them.position[slot]
		if _was.has(slot) and _was[slot][0] == agent:
			_over = maxf(_over, at.distance_to(_was[slot][1]) - them.walk_speed[slot] * 0.05)
			if them.moved[slot] == 0.0:
				_rested[agent] = at
			elif _rested.has(agent):
				_start[agent] = house_at(_rested[agent])
				_rested.erase(agent)
			elif (slot + _looks) % 20 == 0:
				_moving += 1
				var what := place(at, agent, them.target[slot])
				if what != "":
					_faults[what] = int(_faults.get(what, 0)) + 1
					if _faults[what] < 4:
						print("INFO %s at %s, mode %d, to %s" % [what, at, them._mode[slot], them.target[slot]])
		_was[slot] = [agent, at]
	_looks += 1


func ticks(count: int) -> void:
	var until := _looks + count
	while _looks < until:
		await get_tree().process_frame


func live() -> void:
	await setup(Rect2(-90, -90, 180, 170), Vector2(20, 30), 2_000_000_000)
	var lot: ZoneParcel = null
	for item in lots():
		if absf(item.get_centroid().x) < 60.0 and absf(item.frontage_dir.y) > 0.9:
			lot = item
			break
	var house := build_on(lot, design("House", [[Rect2(0, 0, 9, 7), 0, 2, {"roof": "gable"}]]))
	check(house != null and not PathDoors.of(house).is_empty(), "a house with a door")
	for old_home in lots().filter(func(one: ZoneParcel) -> bool: return one != lot).slice(0, 30):
		build_on(old_home, custom(_refusals + lots().size()))
	crowd = main.find_children("*", "CrowdRenderer", true, false)[0]
	GameClock.set_speed(3)
	rig.set_view(ground(0, 0), 0.0, 50.0, 70.0)
	crowd.crowd_resampled.connect(_watch)
	for i in 40:
		await ticks(60)
		if crowd.get_active_count() > 60:
			break
	await ticks(1200)
	print("RESULT the game's own crowd, highest speed: %d people, %d looks at walkers, faults %s, longest step beyond the pace %.4f m" % [crowd.get_active_count(), _moving, _faults, _over])
	await shot("own_fast")
	# paused: nobody moves, not even when the camera does or a path is drawn
	GameClock.set_speed(0)
	await frames(20)
	var still := crowd._slots.position.duplicate()
	var agents := crowd._slots.agent_index.duplicate()
	rig.set_view(ground(12, 0), 0.0, 50.0, 70.0)
	await frames(40)
	var moved := 0
	for slot in still.size():
		moved += int(agents[slot] >= 0 and crowd._slots.agent_index[slot] == agents[slot] and crowd._slots.position[slot] != still[slot])
	check(moved == 0, "paused, camera moved: %d people moved" % moved)
	# one house with a fence and a garden path through it, drawn with the mouse
	GameState.set_mode(GameState.Mode.BUILD)
	var door: Dictionary = PathDoors.of(house)[0]
	var out: Vector2 = door["normal"]
	var side := out.orthogonal()
	var step: Vector2 = door["at"]
	var ahead := lot.get_centroid()
	while Geometry2D.is_point_in_polygon(ahead, lot.get_polygon()):
		ahead += lot.frontage_dir * 0.25
	var deep := (ahead - step).dot(out)
	print("INFO door %s, out %s, front %s, %.1f m to the sidewalk" % [step, out, lot.frontage_dir, deep])
	await aim(step + out * deep * 0.5, rad_to_deg(atan2(-out.x, -out.y)) + 180.0, 45.0, 24.0)
	var line := step + out * (deep * 0.6)
	await act(&"fence_pick:picket")
	fencer.set_option(&"snap", false)
	await pull([line - side * 8, line + side * 8])
	await act(&"path_pick:brick")
	paths.set_option(&"shape", 1)
	paths.set_option(&"width", 1.4)
	paths.set_option(&"snap", false)
	await pull([step + out * 0.05, step + out * deep * 0.5 + side * 1.5, step + out * (deep + 0.8) + side * 3.0])
	ToolService.deactivate()
	await frames(20)
	check(fences.get_fences().size() == 1 and fences.get_links(fences.get_fences()[0]["id"]).size() == 1, "a fence with one gate")
	# our own people in the game's crowd, sent from that house over the street
	var tester: Object = Rig.new()
	service = tester._spawn_sim(16)
	var agent_ids: Array = tester._add_walkers(service, 16)
	if EventBus.sim_tick.is_connected(service._on_sim_tick):
		EventBus.sim_tick.disconnect(service._on_sim_tick) # they go where this probe sends them
	crowd.set_service(service)
	var home_at := Vector2(house.transform.origin.x, house.transform.origin.z)
	var far := home_at
	for other in lane.registry.get_all():
		var there := Vector2(other.transform.origin.x, other.transform.origin.z)
		if not PathDoors.of(other).is_empty() and there.distance_to(home_at) < 90.0 and there.distance_to(home_at) > far.distance_to(home_at):
			far = there
	for agent: int in agent_ids:
		service.get_table().set_plan_position(agent, home_at)
	crowd._slots.setup(crowd.get_max_visible())
	_was.clear()
	_start.clear()
	_over = 0.0
	_faults = {}
	_moving = 0
	GameClock.set_speed(1)
	await ticks(40)
	for i in agent_ids.size():
		service.get_table().set_plan_position(agent_ids[i], far)
		await ticks(14)
		if i == 4:
			print("INFO walk ", crowd._slots.walk_of(crowd._slots.slot_of(agent_ids[0])))
			var gate: Vector3 = fences.get_links(fences.get_fences()[0]["id"])[0]["position"]
			var nearest := INF
			for k in 200:
				await ticks(1)
				var p := crowd._slots.position[crowd._slots.slot_of(agent_ids[1])]
				var now := p.distance_to(Vector2(gate.x, gate.z))
				if now > nearest or now < 0.1:
					break
				nearest = now
			print("RESULT the second one passes %.2f m from the middle of the gate" % nearest)
			GameClock.set_speed(0)
			await look_at_one(agent_ids[1], "eye_gate", out + side * 0.5)
			rig.set_view(ground(line.x, line.y), rad_to_deg(atan2(-out.x, -out.y)) + 180.0, 60.0, 30.0)
			await frames(10)
			await shot("above_gate")
			# erased while they are on it, and the clock stands
			var held := crowd._slots.position.duplicate()
			await act(&"erase_pick:paths")
			await click(px(step + out * 0.8))
			ToolService.deactivate()
			await frames(30)
			check(held == crowd._slots.position, "erased while paused: nobody moved")
			print("INFO garden paths left ", network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path()).size())
			GameClock.set_speed(1)
	await ticks(60)
	await shot("above_erased")
	await ticks(420)
	var ahead_of_all := crowd._slots.slot_of(agent_ids[0])
	for k in 1500:
		if crowd._slots.position[ahead_of_all].distance_to(far) < 45.0:
			break
		await ticks(1)
	GameClock.set_speed(0)
	await look_at_one(agent_ids[0], "eye_street", side)
	GameClock.set_speed(3)
	await ticks(1500)
	var arrived := 0
	for agent: int in agent_ids:
		arrived += int(crowd._slots.position[crowd._slots.slot_of(agent)].distance_to(service.get_table().get_plan_position(agent)) < 0.1)
	check(arrived == agent_ids.size(), "%d of 16 are where they were sent" % arrived)
	print("RESULT sent people: %d looks at walkers, faults %s, longest step beyond the pace %.4f m" % [_moving, _faults, _over])
	# and home again: with the path gone the gate is gone too
	for agent: int in agent_ids:
		service.get_table().set_plan_position(agent, home_at)
	await ticks(3000)
	await shot("above_home")
	print("RESULT and back: %d looks at walkers, faults %s, longest step beyond the pace %.4f m" % [_moving, _faults, _over])


func look_at_one(agent: int, name: String, off: Vector2) -> void:
	var view := Camera3D.new()
	view.fov = 60
	var before := main.get_viewport().get_camera_3d()
	main.get_node("%WorldViewport").add_child(view)
	var at := crowd.get_world_position_of(agent)
	view.look_at_from_position(at + Vector3(off.x, 0, off.y) * 6.0 + Vector3(0, 1.7, 0), at + Vector3(0, 0.8, 0))
	view.make_current()
	crowd.set_camera(view)
	await frames(30)
	var picture: Image = (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()
	picture.resize(1280, int(1280.0 * picture.get_height() / picture.get_width()))
	picture.save_jpg(OS.get_environment("BM_OUT") + "/%s.jpg" % name, 0.85)
	crowd.set_camera(null)
	view.free()
	(rig as Camera3D if (rig as Node) is Camera3D else rig.find_children("*", "Camera3D", true, false)[0] as Camera3D).make_current()
	await frames(5)
