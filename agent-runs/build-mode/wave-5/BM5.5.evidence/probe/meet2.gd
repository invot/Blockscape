extends "meet.gd"
## The joints from close up: a path over a street and a street over a path; a street crossed
## by mouse from sidewalk to sidewalk; water; driveways; a community drawn over paths.


func run() -> void:
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: _last_notice = str(n.get("text", "")))
	await begin("meadow")
	await frames(30)
	network = RoadService.get_network()
	root = main.find_children("*", "RoadRoot", true, false)[0]
	camera = Camera3D.new()
	camera.fov = 45
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	CommandStack.clear()
	match arg(1):
		"joints": await _joints()
		"mouse": await _mouse()
		"water": await _water()
		"community": await _community()
		"driveway": await _driveway()
		"slanted": await _slanted()
		"bare": await _bare()
		"steps": await _steps()
		"garden": await _garden()
		"bridge": await _bridge()
	print("RESULT meet2 %s: %d faults" % [arg(1), faults])


func street(from: Vector2, to: Vector2, kind := &"street") -> bool:
	var plan := network.plan_placement(&"", ground(from.x, from.y), ground(to.x, to.y), RoadProfileLibrary.new(false).get_profile(kind), false, 0.0)
	var done := bool(plan["ok"]) and CommandStack.commit(RoadCommand.new(network, plan))
	print("INFO street ", from, to, done, " ", plan.get("reason"))
	return done


func _joints() -> void:
	camera.make_current()
	for sloped in [false, true]:
		if sloped:
			_slope(0.03)
			await frames(40)
		var name := "slope" if sloped else "flat"
		var z := -40.0
		# a street over a path
		await lay("gravel first", [Vector2(-50, z), Vector2(0, z)], &"gravel")
		await street(Vector2(-25, z - 30), Vector2(-25, z + 30))
		# a path over a street
		await street(Vector2(35, z - 30), Vector2(35, z + 30))
		await lay("gravel after", [Vector2(10, z), Vector2(60, z)], &"gravel")
		await calm()
		for row: Array in [["street_later", -25.0], ["path_later", 35.0]]:
			var x: float = row[1]
			await photo("joint_%s_%s" % [name, row[0]], Vector3(x + 9, 2.4, z + 7), Vector3(x + 1, 0.0, z))
			await photo("joint_%s_%s_near" % [name, row[0]], Vector3(x + 3, 1.6, z + 2.5), Vector3(x + 1, 0.0, z))
		for s in network.get_segments():
			print("INFO  ", s.id, " ", s.profile.profile_id, " ", s.control_points[0].snapped(Vector3.ONE * 0.001), " ", s.control_points[-1].snapped(Vector3.ONE * 0.001), " trim ", root._aprons.get(s.start_node_id, 0.0), " ", root._aprons.get(s.end_node_id, 0.0), " raise ", root._raises.get(s.start_node_id, 0.0), " ", root._raises.get(s.end_node_id, 0.0))
		while CommandStack.get_undo_count() > 0:
			CommandStack.undo()
		await calm()


func drag(points: Array) -> void:
	var px := func(p: Vector2) -> Vector2: return to_screen(ground(p.x, p.y))
	move_to(px.call(points[0]))
	await frames(2)
	button(px.call(points[0]), MOUSE_BUTTON_LEFT, true)
	await frames(2)
	for i in range(1, points.size()):
		for k in 8:
			move_to(px.call((points[i - 1] as Vector2).lerp(points[i], (k + 1.0) / 8)), MOUSE_BUTTON_MASK_LEFT)
			await frames(1)
	await frames(4)


func _mouse() -> void:
	await street(Vector2(0, -80), Vector2(0, -10))
	await calm()
	(main.get_node("%RTSCamera3D") as RTSCamera3D).set_view(Vector3(0, 0, -45), 0.0, 60.0, 45.0)
	await frames(50)
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	EventBus.action_requested.emit(&"path_pick:brick", null)
	await frames(5)
	var half := network.get_segments()[-1].get_total_width() * 0.5
	var n := 0
	for start: float in [half + 5.0, half + 0.6, half - 0.5, half - 1.2, half - 2.5, 0.5]:
		for slant: float in [0.0, 0.5, 3.0]:
			var count := CommandStack.get_undo_count()
			_last_notice = ""
			await drag([Vector2(-start, -45), Vector2(half + 6, -45 + slant)])
			var quote := root.path_tool.get_cost_preview()
			if n == 6:
				await shot("mouse_before_release")
			var to := to_screen(ground(half + 6, -45 + slant))
			button(to, MOUSE_BUTTON_LEFT, false)
			await frames(5)
			var built := CommandStack.get_undo_count() - count
			if n == 6:
				await shot("mouse_after_release")
			print("INFO from %.1f m, slant %.1f: shown valid %s (%d cents) | built %d %s" % [start, slant, quote["valid"], quote["total_cents"], built, _last_notice])
			if quote["valid"] and built == 0:
				fault("a path over the street, shown as possible, is refused on release")
			if built > 0:
				CommandStack.undo()
				await calm()
			n += 1


func _water() -> void:
	camera.make_current()
	var brush := stroke("Lake", Vector2(20, -50), Vector2(26, -45))
	await calm()
	var low := INF
	for i in 40:
		low = minf(low, TerrainService.get_height_at(-10 + i, -48))
	print("INFO lake ", brush, " lowest ", low)
	for id in PathSurfaces.IDS:
		var r: Dictionary = await lay("%s through the lake" % id, [Vector2(-10, -48), Vector2(50, -48)], id)
		check(not r["built"], "%s: no path through water" % id)
	var before := world()
	var mark := CommandStack.get_undo_count()
	await lay("concrete beside the lake", [Vector2(-10, -80), Vector2(50, -80)], &"concrete")
	# A river dug under a standing path.
	await lay("brick, then a river", [Vector2(-60, -40), Vector2(-10, -44)], &"brick")
	print("INFO river ", stroke("River", Vector2(-35, -70), Vector2(-35, -10)))
	await calm()
	await audit("river under a path")
	await photo("river_under_path", Vector3(-20, 9, -22), Vector3(-35, -1, -42))
	while CommandStack.get_undo_count() > mark:
		CommandStack.undo()
	await calm()
	compare(before, world(), "river and paths undone")


func _community() -> void:
	camera.make_current()
	await lay("concrete across the land", [Vector2(-70, 70), Vector2(0, 90), Vector2(70, 110)], &"concrete", {"curved": true})
	await lay("dirt across the land", [Vector2(-70, 130), Vector2(70, 60)], &"dirt")
	var before := world()
	var count := CommandStack.get_undo_count()
	var lots_before := parcels.get_count()
	await add_community(Rect2(-90, 40, 180, 110), Vector2(24, 32))
	await calm()
	print("INFO community over paths: steps ", CommandStack.get_undo_count() - count, " lots ", lots_before, " to ", parcels.get_count())
	await audit("community over paths")
	await photo("community_on_paths", Vector3(0, 85, 185), Vector3(0, 0, 95))
	var on_lots := {}
	for s in network.get_segments():
		if not s.profile.is_surfaced():
			continue
		for lot in parcels.parcels_intersecting_polygon(PackedVector2Array([Vector2(-90, 40), Vector2(90, 40), Vector2(90, 150), Vector2(-90, 150)])):
			for q in s.control_points:
				if Geometry2D.is_point_in_polygon(Vector2(q.x, q.z), lot.get_polygon()):
					on_lots[lot.id] = int(on_lots.get(lot.id, 0)) + 1
	print("INFO new lots with a public path on them: ", on_lots.size(), " private ", network.get_segments().filter(func(s: RoadSegment) -> bool: return s.is_private()).size())
	var free := big_lots()
	print("INFO lots that take a property: ", free.size())
	for lot in lots().slice(0, 22):
		if on_lots.has(lot.id) and build_on(lot, cottage()) != null:
			await calm()
			await audit("house over a public path")
			var c: Vector2 = lot.get_centroid()
			await photo("house_over_public_path", Vector3(c.x + 16, 12, c.y + 18), Vector3(c.x, 0, c.y))
			break
	# Shape, erase and undo what now lies across lots.
	for s in network.get_segments():
		if s.profile.is_surfaced():
			var again := PathPlan.replace(network, s.path_id, &"gravel", &"")
			print("INFO replace on lots: ", again["ok"], " ", again["reason"])
			if again["ok"]:
				check(CommandStack.commit(RoadCommand.new(network, again)), "replaced")
			break
	await calm()
	await audit("replaced on lots")
	while CommandStack.get_undo_count() > count:
		if not CommandStack.undo():
			fault("undo: " + _last_notice)
			break
	await calm()
	compare(before, world(), "community over paths undone")


func _driveway() -> void:
	camera.make_current()
	await add_community(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	await calm()
	CommandStack.clear()
	var home: BuildingInstance = null
	for lot in lots():
		home = build_on(lot, suburban())
		if home != null and not RoadService.capture_curb_state().is_empty():
			break
	await calm()
	print("INFO curbs ", _canon(RoadService.capture_curb_state()).left(300))
	var lot := parcels.get_parcel(home.parcel_id)
	var door: Dictionary = PathDoors.of(home)[0]
	var at: Vector2 = door["at"]
	var out: Vector2 = door["normal"]
	var gate := Vector2.ZERO
	for k in 80:
		gate = at + out * k * 0.5
		if StreetZones.covers(root.ribbons.streets().near(Rect2(gate, Vector2.ZERO).grow(20)), gate):
			break
	var before := world()
	for id: StringName in [&"brick", &"boardwalk"]:
		var r: Dictionary = await lay("%s from the door" % id, [at, gate + out * 2.0], id, {"width": 1.4})
		var beside := out.orthogonal()
		var e := at + out * 6 + beside * 4
		await photo("door_%s" % id, Vector3(e.x, 1.8, e.y), Vector3(at.x, 0.4, at.y))
		e = gate + out * 4 + beside * 9
		await photo("gate_%s" % id, Vector3(e.x, 3.0, e.y), Vector3(gate.x, 0.0, gate.y))
		e = gate + out * 22 + beside * 14
		await photo("lot_%s" % id, Vector3(e.x, 20.0, e.y), Vector3(at.x, 0.0, at.y))
		if r["built"]:
			CommandStack.undo()
			await calm()
			compare(before, world(), "%s from the door undone" % id)
	# along and over the driveway: from the lot's side to its middle, close to the house
	var c: Vector2 = lot.get_centroid()
	await lay("path over the driveway", [gate - out * 3 + out.orthogonal() * 9, gate - out * 3 - out.orthogonal() * 9], &"flagstone")
	await photo("over_driveway", Vector3((gate + out * 6).x, 9.0, (gate + out * 6).y), Vector3((gate - out * 3).x, 0, (gate - out * 3).y))
	await audit("path over the driveway")


## The community of _community() on land without paths, or with only one of the two.
func _bare() -> void:
	camera.make_current()
	if arg(2) == "concrete":
		await lay("concrete across the land", [Vector2(-70, 70), Vector2(0, 90), Vector2(70, 110)], &"concrete", {"curved": true})
	if arg(2) == "walkway":
		await street(Vector2(-70, 70), Vector2(70, 110), &"walkway")
	await add_community(Rect2(-90, 40, 180, 110), Vector2(24, 32))
	await calm()
	await photo("community_" + arg(2, "bare"), Vector3(0, 85, 185), Vector3(0, 0, 95))
	for s in network.get_segments():
		if s.profile.is_path() or s.get_length() < 12.0:
			print("INFO  ", s.id, " ", s.profile.profile_id, " %.1f m " % s.get_length(), s.control_points[0].snapped(Vector3.ONE * 0.1), s.control_points[-1].snapped(Vector3.ONE * 0.1))


func _slanted() -> void:
	camera.make_current()
	_slope(0.03)
	await frames(40)
	await lay("long gravel", [Vector2(-70, -48), Vector2(-30, -44), Vector2(20, -50), Vector2(70, -44)], &"gravel", {"curved": true})
	await street(Vector2(-10, -85), Vector2(-6, -25))
	await street(Vector2(40, -85), Vector2(44, -25))
	await calm()
	var n := 0
	for s in network.get_segments():
		if s.profile.is_path():
			continue
		print("INFO  ", s.id, " ", s.profile.profile_id, " ", s.control_points[0].snapped(Vector3.ONE * 0.001), s.control_points[-1].snapped(Vector3.ONE * 0.001), " trims ", root._aprons.get(s.start_node_id, 0.0), " ", root._aprons.get(s.end_node_id, 0.0))
		var p := s.control_points[-1]
		if p.z > -60 and p.z < -30:
			await photo("slant_%d" % n, Vector3(p.x + 1, 3.0, p.z + 6), Vector3(p.x, 0, p.z))
			n += 1
	# The same street with no path under it.
	await street(Vector2(-60, -85), Vector2(-56, -25))


## How far two pieces of one street differ in height where a path cut them.
func _steps() -> void:
	_slope(0.03)
	await frames(40)
	for kind: StringName in [&"gravel", &"brick", &"walkway"]:
		var worst := 0.0
		var rows := PackedStringArray()
		for k in 8:
			var x := -84.0 + k * 24.0
			await street(Vector2(x, -85), Vector2(x + k, -25))
			if kind == &"walkway":
				await street(Vector2(x - 14, -50 + k), Vector2(x + 16, -56), &"walkway")
			else:
				await lay("%s %d" % [kind, k], [Vector2(x - 12, -50 + k), Vector2(x + 16, -56)], kind)
			await calm()
			var node: RoadNode = null
			for n in network.get_nodes():
				var arms := StreetZones.arms(network, n)
				if arms.size() == 2 and n.segment_ids.size() == 4 and absf(n.position.x - x) < 12:
					node = n
			if node == null:
				continue
			var ends := []
			for arm in StreetZones.arms(network, node):
				var first := arm.start_node_id == node.id
				var other := arm.end_node_id if first else arm.start_node_id
				var t := StreetHeights.tops_of(arm, float(root._aprons.get(node.id, 0.0)) if first else 0.0, 0.0 if first else float(root._aprons.get(node.id, 0.0)),
					float(root._raises.get(arm.start_node_id, 0.0)), float(root._raises.get(arm.end_node_id, 0.0)))
				ends.append(t["tops"][0 if first else -1])
			var step := absf(ends[0] - ends[1])
			worst = maxf(worst, step)
			rows.append("%.3f" % step)
		print("INFO %s: steps at the cut %s, worst %.3f m, slabs there %s" % [kind, ", ".join(rows), worst, network.get_nodes().filter(func(n: RoadNode) -> bool: return n.segment_ids.size() == 4 and root._aprons.has(n.id)).size()])
		while CommandStack.get_undo_count() > 0:
			CommandStack.undo()
		await calm()


## Garden paths of several houses from the door to the street, beside a driveway, from the
## eye, the builder's distance and the district; then the house is moved over its own path.
func _garden() -> void:
	camera.make_current()
	await add_community(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	await calm()
	CommandStack.clear()
	var n := 0
	var free := lots()
	for id: StringName in [&"brick", &"boardwalk", &"gravel", &"flagstone"]:
		var home: BuildingInstance = null
		var plan := cottage()
		plan.name = "g%d" % n
		while home == null and not free.is_empty():
			var lot: ZoneParcel = free.pop_front()
			var c := lot.get_centroid()
			var near: Dictionary = network.nearest_street(c, 80.0)
			var deep: float = absf((c - (near["point"] as Vector2)).length())
			if deep < 20.0:
				continue
			home = build_on(lot, plan)
			if home != null:
				var at0: Dictionary = PathDoors.of(home)[0]
				var street0: Vector2 = network.nearest_street(at0["at"], 80.0)["point"]
				if (street0 - (at0["at"] as Vector2)).dot(at0["normal"]) < 6.0:
					CommandStack.undo()
					home = null
		if home == null:
			print("INFO no lot for ", id)
			break
		await calm()
		var door: Dictionary = PathDoors.of(home)[0]
		var at: Vector2 = door["at"]
		var out: Vector2 = door["normal"]
		var street := network.nearest_street(at, 80.0)
		var gate: Vector2 = street["point"]
		var half := network.get_segment(street["segment_id"]).get_total_width() * 0.5
		var beside := out.orthogonal()
		var rim := gate - (gate - at).normalized() * half
		# a driveway right beside where the path will end
		var side := 1 if network.get_segment(street["segment_id"]).control_points[0].distance_to(ground(rim.x, rim.y)) > 0 else -1
		for s: int in [side, -side]:
			var made := RoadService.prepare_driveway_connection({"point": rim + beside * 3.2, "segment_id": street["segment_id"], "side": s, "width_m": 3.0})
			if made["ok"] and RoadService.apply_curb_plan(made["plan"])["ok"]:
				print("INFO driveway beside ", id)
				break
		var before := world()
		var r: Dictionary = await lay("garden %s" % id, [at, at + out * 2.5, gate], id, {"width": 1.3})
		if not r["built"]:
			print("INFO   door %s out %s gate %s half %.1f lot %s holds door %s, rim %s; open runs %s" % [at, out, gate, half, home.parcel_id, Geometry2D.is_point_in_polygon(at, parcels.get_parcel(home.parcel_id).get_polygon()), Geometry2D.is_point_in_polygon(rim - (rim - at).normalized(), parcels.get_parcel(home.parcel_id).get_polygon()),
				PathRules.open_runs(PathShape.build(PackedVector2Array([at, at + out * 2.5, gate]), PackedFloat32Array([1.3, 1.3, 1.3]), false)["points"], StreetZones.of(network).near(Rect2(at, Vector2.ZERO).expand(gate).grow(40)))])
			CommandStack.undo()
			continue
		check(r["built"] and PathDoors.is_reached(at), "%s: door reached" % id)
		check(RoadService.get_segments().filter(func(s: RoadSegment) -> bool: return s.is_private()).size() == n + 1, "%s: a garden path, the street uncut" % id)
		await settle()
		var e := at + out * 6 + beside * 3.5
		await photo("garden_%s_door" % id, Vector3(e.x, 1.7, e.y), Vector3(at.x + out.x, 0.3, at.y + out.y))
		e = rim + out * 5 - beside * 4
		await photo("garden_%s_gate" % id, Vector3(e.x, 2.2, e.y), Vector3(rim.x, 0.0, rim.y))
		e = rim + out * 14 + beside * 12
		await photo("garden_%s_yard" % id, Vector3(e.x, 16.0, e.y), Vector3(at.x, 0.0, at.y))
		var after := world()
		CommandStack.undo()
		await calm()
		compare(before, world(), "garden %s undone" % id)
		CommandStack.redo()
		await calm()
		compare(after, world(), "garden %s redone" % id)
		if n == 0:
			await photo("garden_district", Vector3(rim.x + 60, 110, rim.y + 130), Vector3(rim.x, 0, rim.y))
		n += 1
	await audit("garden paths")


## A road bridge over a river: a path that joins its end, one along the bank, one straight
## under or over the deck; then the bridge goes and comes back.
func _bridge() -> void:
	camera.make_current()
	stroke("River", Vector2(0, -90), Vector2(0, -10))
	await frames(60)
	var a := Vector2(-24, -50)
	var b := Vector2(24, -50)
	var plan := network.plan_placement(&"", ground(a.x, a.y), ground(b.x, b.y), RoadProfileLibrary.new(false).get_profile(&"street"), false, 0.0)
	print("INFO bridge plan ", plan["ok"], " ", plan.get("reason"))
	plan["bridge"] = true
	plan["bridge_style"] = 0
	check(CommandStack.commit(RoadCommand.new(network, plan)), "the bridge is built")
	await street(Vector2(-70, -50), a)
	await calm()
	var before := world()
	var mark := CommandStack.get_undo_count()
	var tries: Array = [
		["joins the end", [Vector2(24, -50), Vector2(50, -46)]],
		["along the bank, under the deck", [Vector2(-17, -80), Vector2(-17, -20)]],
		["across the deck in the middle", [Vector2(0, -75), Vector2(0, -25)]],
		["beside the bridge", [Vector2(-60, -30), Vector2(-26, -34)]],
	]
	for id: StringName in [&"gravel", &"brick", &"boardwalk"]:
		for row: Array in tries:
			var r: Dictionary = await lay("%s %s" % [id, row[0]], row[1], id)
			print("INFO ", id, " ", row[0], ": built ", r["built"], " ", r.get("reason", r.get("plan", {}).get("reason", "")))
		await calm()
		await audit("%s at the bridge" % id)
		await photo("bridge_%s_end" % id, Vector3(38, 4, -36), Vector3(24, 0, -50))
		await photo("bridge_%s_high" % id, Vector3(-30, 45, 10), Vector3(0, 0, -50))
		while CommandStack.get_undo_count() > mark:
			CommandStack.undo()
		await calm()
		compare(before, world(), "%s at the bridge undone" % id)
	await audit("bridge alone")
