extends "meet2.gd"
## Gate round 2: again.gd <across|wet|cuts|lump|walk> [seed]. Everything is drawn at random.

var reasons := {}


func run() -> void:
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: _last_notice = str(n.get("text", "")))
	dice.seed = int(arg(2, "901"))
	await begin("meadow")
	await frames(30)
	network = RoadService.get_network()
	root = main.find_children("*", "RoadRoot", true, false)[0]
	camera = Camera3D.new()
	camera.fov = 45
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	if arg(1) != "walk":
		camera.make_current()
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(900_000_000_0)
	CommandStack.clear()
	match arg(1):
		"across": await _across()
		"wet": await _wet()
		"cuts": await _cuts()
		"lump": await _lump()
		"walk": await _walk()
	print("INFO reasons ", reasons)
	print("RESULT again %s %s: %d faults" % [arg(1), arg(2, "901"), faults])


## Draw, and undo unless `keep`. Shown as possible must mean built; undo must be exact.
func attempt(what: String, grips: PackedVector2Array, keep := false, exact := false) -> Dictionary:
	var plan := PathPlan.stroke(network, {"grips": grips, "surface": PathSurfaces.IDS[dice.randi() % 7], "width": dice.randf_range(0.6, 5.0), "curved": dice.randf() < 0.5})
	var key := str(plan["reason"]).left(48) if not plan["ok"] else "built"
	if plan["ok"]:
		var was := world() if exact else {}
		var funds := EconomyManager.get_balance_cents()
		_last_notice = ""
		if not CommandStack.commit(RoadCommand.new(network, plan)):
			key = "LATE " + _last_notice.left(60)
			fault("%s %s: shown as possible, refused on release: %s" % [what, grips, _last_notice])
		else:
			if funds - EconomyManager.get_balance_cents() != plan["charge_cents"]:
				fault("%s: price" % what)
			for s in network.get_segments():
				if s.get_length() < 0.3:
					fault("%s %s: a piece of %.2f m" % [what, grips, s.get_length()])
			if not keep:
				CommandStack.undo()
			if exact and not keep:
				await calm()
				compare(was, world(), "%s undone" % what)
	reasons.get_or_add(what, {})[key] = int(reasons[what].get(key, 0)) + 1
	return plan


func _across() -> void:
	_slope(dice.randf_range(-0.04, 0.04))
	await frames(40)
	# two streets in a row 22 m apart, a third joining (T), a full junction, dead ends, a curve
	await street(Vector2(-80, -60), Vector2(80, -60))
	await street(Vector2(-80, -36), Vector2(80, -36), &"lane")
	await street(Vector2(-30, -60), Vector2(-30, -95))
	await street(Vector2(30, -95), Vector2(30, 5), &"avenue")
	var plan := network.plan_placement(&"", ground(-70, 0), ground(10, 10), RoadProfileLibrary.new(false).get_profile(&"street"), true, 14.0)
	check(plan["ok"] and CommandStack.commit(RoadCommand.new(network, plan)), "a curved street")
	await calm()
	print("INFO streets ", network.get_segments().size(), " nodes ", network.get_nodes().size())
	var streets := network.get_segments().duplicate()
	for i in 700:
		var what: String = ["across", "two streets", "junction", "dead end", "along"][i % 5]
		var s: RoadSegment = streets[dice.randi() % streets.size()]
		var d := dice.randf() * s.get_length()
		var p := s.sample_point(d)
		var t := s.sample_tangent(d)
		var c := Vector2(p.x, p.z)
		var way := Vector2(t.x, t.z).normalized().orthogonal().rotated(dice.randf_range(-0.9, 0.9)) * (1 if dice.randf() < 0.5 else -1)
		var half := s.get_total_width() * 0.5
		var a := c - way * dice.randf_range(0, half + 8)
		var b := c + way * dice.randf_range(1, half + 14)
		match what:
			"two streets":
				a = Vector2(dice.randf_range(-70, 70), dice.randf_range(-74, -56))
				b = Vector2(a.x + dice.randf_range(-14, 14), dice.randf_range(-42, -24))
			"junction", "dead end":
				var nodes := network.get_nodes().filter(func(n: RoadNode) -> bool: return (n.segment_ids.size() > 1) == (what == "junction"))
				c = (nodes[dice.randi() % nodes.size()] as RoadNode).get_position_2d()
				way = Vector2.from_angle(dice.randf() * TAU)
				a = c + way * dice.randf_range(1, 22) + way.orthogonal() * dice.randf_range(-9, 9)
				b = c - way * dice.randf_range(1, 22) + way.orthogonal() * dice.randf_range(-9, 9)
			"along":
				b = a + Vector2(t.x, t.z).normalized() * dice.randf_range(3, 30) + way * dice.randf_range(-3, 3)
		var grips := PackedVector2Array([a])
		if dice.randf() < 0.4:
			grips.append(a.lerp(b, dice.randf_range(0.2, 0.8)) + (b - a).orthogonal().normalized() * dice.randf_range(-6, 6))
		grips.append(b)
		await attempt(what, grips, false, i % 20 < 5)
	# Twelve that stay, with crossings over each other and the streets; then part against full.
	for round in 3:
		for i in 8:
			var a := Vector2(dice.randf_range(-70, 70), dice.randf_range(-90, 0))
			await attempt("standing", PackedVector2Array([a, a + Vector2.from_angle(dice.randf() * TAU) * dice.randf_range(10, 45)]), true)
			await calm()
		await audit("standing paths, round %d" % round)
	await photo("across", Vector3(0, 90, 20), Vector3(0, 0, -45))


## Water anywhere under the drawn band, measured here on a finer grid than the rule's own.
func depth_of(line: Dictionary) -> float:
	var low := INF
	var at := PathShape.lengths(line["points"])
	var d := 0.0
	while d < at[-1]:
		var q: Vector2 = PathShape.point_at(line["points"], at, d)
		var r: Vector2 = PathShape.point_at(line["points"], at, minf(d + 0.05, at[-1]))
		var side := (r - q).normalized().orthogonal()
		for k in 9:
			var w: Vector2 = q + side * float(line["widths"][0]) * (k / 8.0 - 0.5)
			low = minf(low, TerrainService.get_height_at(w.x, w.y))
		d += 0.15
	return low


func _wet() -> void:
	for k in 5:
		var a := Vector2(dice.randf_range(-70, 70), dice.randf_range(-90, 0))
		print("INFO water ", stroke("Lake" if k % 2 == 0 else "River", a, a + Vector2.from_angle(dice.randf() * TAU) * dice.randf_range(3, 50)))
	await calm()
	await photo("wet", Vector3(0, 100, 40), Vector3(0, 0, -45))
	var through := 0
	var worst := 0.0
	var needless := 0
	var tried := 0
	for i in 900:
		var a := Vector2(dice.randf_range(-90, 90), dice.randf_range(-100, 10))
		var way := Vector2.from_angle(dice.randf() * TAU)
		var grips := PackedVector2Array([a])
		for k in dice.randi_range(1, 3):
			way = way.rotated(dice.randf_range(-0.9, 0.9))
			grips.append(grips[-1] + way * dice.randf_range(4, 40))
		var width := dice.randf_range(0.6, 5.0)
		var plan := PathPlan.stroke(network, {"grips": grips, "surface": PathSurfaces.IDS[i % 7], "width": width, "curved": i % 2 == 0})
		var line := PathShape.build(grips, PackedFloat32Array(range(grips.size()).map(func(_k: int) -> float: return width)), i % 2 == 0)
		var low := depth_of(line)
		tried += 1
		if plan["ok"] and low < PathRules.WATER_LEVEL_M:
			through += 1
			worst = minf(worst, low)
		if not plan["ok"] and str(plan["reason"]).contains("water") and low > PathRules.WATER_LEVEL_M + 0.03:
			needless += 1
			print("INFO refused for water, lowest %.3f at %s width %.1f" % [low, grips, width])
	print("INFO water: %d strokes, %d allowed over ground below the water line (worst %.3f), %d refused without water" % [tried, through, worst, needless])
	check(worst > -0.2 and needless == 0, "paths and water agree")


## Slopes of any size and direction under streets of any direction, cut by paths; the step
## between the two pieces, from the drawn mesh heights.
func _cuts() -> void:
	for grade: float in [0.03, -0.03, 0.07, -0.07]:
		_slope(grade)
		await frames(40)
		var worst := 0.0
		var seen := 0
		for kind: StringName in [&"street", &"avenue", &"lane"]:
			for turn: float in [0.0, 0.5, 1.1, 1.6, 2.4]:
				var mid := Vector2(dice.randf_range(-30, 30), dice.randf_range(-60, -30))
				var way := Vector2.from_angle(turn)
				if not await street(mid - way * 35, mid + way * 35, kind):
					continue
				var off := way.orthogonal().rotated(dice.randf_range(-0.6, 0.6)) * 16
				var at := mid + way * dice.randf_range(-12, 12)
				for k in 2:
					await attempt("cut", PackedVector2Array([at - off + way * k * 9, at + off + way * k * 9]), true)
				await calm()
				for node in network.get_nodes():
					var arms := StreetZones.arms(network, node)
					if arms.size() != 2 or node.segment_ids.size() < 3:
						continue
					var ends := []
					for arm in arms:
						var first := arm.start_node_id == node.id
						var trim := float(root._aprons.get(node.id, 0.0))
						var t := StreetHeights.tops_of(arm, trim if first else 0.0, 0.0 if first else trim, float(root._raises.get(arm.start_node_id, 0.0)), float(root._raises.get(arm.end_node_id, 0.0)))
						ends.append(t["tops"][0 if first else -1])
					seen += 1
					worst = maxf(worst, absf(ends[0] - ends[1]))
				await audit("cut %s %.2f %.1f" % [kind, grade, turn])
				if kind == &"street" and turn == 0.5:
					await photo("cut_%.2f" % grade, Vector3(at.x + off.x * 0.2 + way.x * 7, 2.6, at.y + off.y * 0.2 + way.y * 7), Vector3(at.x, 0, at.y))
				while CommandStack.get_undo_count() > 0:
					CommandStack.undo()
				await calm()
		print("INFO grade %.2f: %d cuts, worst step %.4f m" % [grade, seen, worst])
		check(worst < 0.001 and seen > 10, "both pieces of a cut street are level, grade %.2f" % grade)


## The street laid over a path on a slope: its centre line against the same street laid
## without the path, and against one laid over an old footpath.
func _lump() -> void:
	for grade: float in [0.03, 0.06, 0.1]:
		_slope(grade)
		await frames(40)
		for turned in [false, true]:
			var a := Vector2(0, -85) if not turned else Vector2(-40, -50)
			var b := Vector2(3, -20) if not turned else Vector2(40, -47)
			var p := Vector2(-20, -50) if not turned else Vector2(-2, -75)
			var q := Vector2(20, -52) if not turned else Vector2(2, -25)
			await street(a, b)
			await calm()
			var plain := _profile(a, b)
			CommandStack.undo()
			for kind: StringName in [&"gravel", &"brick", &"walkway"]:
				if kind == &"walkway":
					await street(p, q, kind)
				else:
					await lay("%s first" % kind, [p, q], kind)
				await street(a, b)
				await calm()
				var now := _profile(a, b)
				var most := 0.0
				var bend := 0.0
				for i in now.size():
					most = maxf(most, absf(now[i] - plain[i]))
					if i > 0:
						bend = maxf(bend, absf(now[i] - now[i - 1] - plain[i] + plain[i - 1]) / 0.5)
				print("INFO lump grade %.2f %s, %s first: up to %.3f m off the street without a path, grade changed by up to %.1f %%" % [grade, "along" if turned else "across", kind, most, bend * 100])
				if grade == 0.06:
					var m := (a + b) * 0.5
					var way := (b - a).normalized()
					var e := m - way * 14 + way.orthogonal() * 9
					await photo("lump_%s_%s" % [kind, turned], Vector3(e.x, 2.2, e.y), Vector3(m.x, 0, m.y))
				while CommandStack.get_undo_count() > 0:
					CommandStack.undo()
				await calm()


func _profile(a: Vector2, b: Vector2) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n := int(a.distance_to(b) / 0.5)
	for i in n:
		var q := a.lerp(b, (i + 0.5) / n)
		out.append(TerrainService.get_surface_height_at(q.x, q.y))
	return out


## Drawn from sidewalk to sidewalk and nothing else.
func _walk() -> void:
	await street(Vector2(0, -80), Vector2(0, -10))
	await calm()
	var half := network.get_segments()[-1].get_total_width() * 0.5
	(main.get_node("%RTSCamera3D") as RTSCamera3D).set_view(Vector3(0, 0, -45), 0.0, 60.0, 45.0)
	await frames(40)
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	EventBus.action_requested.emit(&"path_pick:brick", null)
	await frames(5)
	for row: Array in [["sidewalk to sidewalk", half - 0.8, half - 0.8], ["one step beyond", half - 0.8, half + 1.5]]:
		var count := CommandStack.get_undo_count()
		_last_notice = ""
		await drag([Vector2(-row[1], -45), Vector2(row[2], -45)])
		var quote: Dictionary = root.path_tool.get_cost_preview()
		await shot("walk_before_%s" % str(row[0]).replace(" ", "_"))
		button(to_screen(ground(row[2], -45)), MOUSE_BUTTON_LEFT, false)
		await calm()
		await shot("walk_after_%s" % str(row[0]).replace(" ", "_"))
		print("INFO %s: preview %s | undo steps %d | notice '%s' | path pieces %d | crossing node arms %s" % [row[0], quote, CommandStack.get_undo_count() - count, _last_notice,
			network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_surfaced()).size(), network.get_nodes().map(func(n: RoadNode) -> int: return n.segment_ids.size())])
		while CommandStack.get_undo_count() > count:
			CommandStack.undo()
		await calm()
