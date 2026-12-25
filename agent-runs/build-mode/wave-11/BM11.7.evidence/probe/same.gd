extends "ui.gd"
## Old and new RoadClearance side by side: the same sentence for every street, and the time.
const OLD := preload("clear_old.gd")
const NEW := preload("clear_new.gd")

func run() -> void:
	await begin()
	EconomyManager.set_balance_cents(2_000_000_000)
	var wild := arg(2) == "wild"
	if wild:
		await add_community(Rect2(-185, 30, 170, 150), Vector2(18, 28))
		await add_community(Rect2(15, 30, 170, 150), Vector2(14, 24), 70.0)
	else:
		await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	for lot in lots():
		if houses.size() < 300:
			var one := build_on(lot, custom(houses.size()))
			if one != null:
				houses.append(one)
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	var net := RoadService.get_network()
	if wild:
		more_roads(net)
	print("INFO %d houses, %d streets" % [houses.size(), net.get_segments().size()])
	var asked := 0
	var refused := 0
	var other := 0
	var a := 0
	var b := 0
	var worst := 0
	for segment in net.get_segments():
		for turn in 12:
			var without := {}
			for i in houses.size():
				if turn > 0 and (i * 7 + turn) % (turn + 1) != 0:
					without[houses[i].id] = true
			for near: RoadSegment in net.get_segments():
				if turn > 6 and hash([near.id, turn]) % 4 == 0:
					without[near.id] = true
			var line := segment.get_plan_polyline()
			var moved := PackedVector2Array()
			if turn % 3 == 2:
				for point in line:
					moved.append(point + Vector2(turn * 3 - 15, turn))
			var t := Time.get_ticks_usec()
			var old := OLD.removal_problem(net, segment, moved, without)
			a += Time.get_ticks_usec() - t
			t = Time.get_ticks_usec()
			var now := NEW.removal_problem(net, segment, moved, without)
			t = Time.get_ticks_usec() - t
			b += t
			worst = maxi(worst, t)
			asked += 1
			refused += int(not old.is_empty())
			if old != now:
				other += 1
				if other < 4:
					print("INFO differs: ", old, " <> ", now)
	print("RESULT %d questions, %d refused, %d answered differently; old %d ms, new %d ms, worst %.1f ms" % [asked, refused, other, a / 1000, b / 1000, worst / 1000.0])


## Bends, dead ends, slopes and bridges beside and across the lots, straight into the network.
func more_roads(net: RoadNetwork) -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = 11
	var kinds: Array = ScenarioService.PROFILES.keys()
	for i in (12 if arg(3) == "few" else 40):
		var from := Vector3(dice.randf_range(-190, 190), 0, dice.randf_range(20, 190))
		var points := PackedVector3Array([from])
		var way := dice.randf() * TAU
		var climb: float = [0.0, 0.0, 6.0, -3.0][i % 4]
		for bend in 1 + i % 4:
			way += dice.randf_range(-1.2, 1.2)
			from += Vector3(cos(way), 0, sin(way)) * dice.randf_range(12, 60)
			from.y += climb
			points.append(from)
		var a := net.add_node(points[0])
		var b := net.add_node(points[points.size() - 1])
		net.add_segment(a.id, b.id, RoadProfile.from_dict(ScenarioService.PROFILES[kinds[i % kinds.size()]].duplicate(true)), points)
