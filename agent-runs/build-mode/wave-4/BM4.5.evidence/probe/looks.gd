extends "ground.gd"
## looks.gd gust | pop [wood|flowers|street] | biome <name> <border> | pause | orbit

var camera: Camera3D
var wind: EnvironmentService


func run() -> void:
	wind = ServiceLocator.get_service(&"environment")
	match arg(1):
		"gust": await _gust()
		"pop": await _pop()
		"biome": await _biome()
		"pause": await _pause()
		"orbit": await _orbit()
		"heads": await _heads()


func free_camera(hide_hud: bool = true) -> void:
	camera = Camera3D.new()
	camera.far = 3000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	if hide_hud:
		for node: Node in main.find_children("HUDRoot", "", true, false) + main.find_children("*", "ZoneOverlayMesh", true, false) + main.find_children("*", "CommunityOverlay", true, false):
			node.visible = false


func world_image() -> Image:
	await drawn(1)
	return (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()


## Does the brightness of the lawn, seen from district height, follow the gust?
func _gust() -> void:
	await begin("meadow")
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	for i in 6:
		build_on(lots()[0], cottage())
	await paint_cover(Rect2(-100, -100, 60, 60), TerrainBrush.Mix.WOODLAND)
	free_camera()
	for view: Array in [["district", Vector3(0, 150, 60), Vector3(0, 0, -40)], ["far", Vector3(0, 230, 200), Vector3(0, 0, -20)]]:
		camera.look_at_from_position(view[1], view[2])
		await settle()
		var points: Array[Vector2] = []
		for x in range(-30, 100, 8):
			for z in range(-100, 40, 8):
				points.append(Vector2(x, z))
		var light := {}
		var gusts := {}
		for p in points:
			light[p] = []
			gusts[p] = []
		var clock := [GameClock.get_hour(), GameClock.get_day(), EconomyManager.get_balance_cents(), var_to_str(GameState.save_state())]
		for k in 40:
			var image := await world_image()
			for p in points:
				var at := camera.unproject_position(ground(p.x, p.y))
				var sum := 0.0
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						sum += image.get_pixel(clampi(int(at.x) + dx, 0, image.get_width() - 1), clampi(int(at.y) + dy, 0, image.get_height() - 1)).get_luminance()
				light[p].append(sum * 255.0 / 25.0)
				gusts[p].append(wind.gust_at(p))
			if k in [0, 10, 20]:
				await shot("gust_%s_%d" % [view[0], k])
			await get_tree().create_timer(0.15).timeout
		var follow := 0
		var mean := 0.0
		var span: Array[float] = []
		for p in points:
			var r := _correlation(light[p], gusts[p])
			mean += r / points.size()
			follow += 1 if r > 0.6 else 0
			span.append((light[p].max() - light[p].min()))
		print("RESULT gust | %s | %d of %d lawn points brighten with the gust (r > 0.6), mean r %.2f | swing p50 %.1f p95 %.1f of 255" % [view[0], follow, points.size(), mean, pct(span, 0.5), pct(span, 0.95)])
		check([GameClock.get_hour(), GameClock.get_day(), EconomyManager.get_balance_cents(), var_to_str(GameState.save_state())] == clock, "paused: clock, money and saved state stand still")


func _correlation(a: Array, b: Array) -> float:
	var ma := 0.0
	var mb := 0.0
	for i in a.size():
		ma += a[i] / a.size()
		mb += b[i] / b.size()
	var ab := 0.0
	var aa := 0.0
	var bb := 0.0
	for i in a.size():
		ab += (a[i] - ma) * (b[i] - mb)
		aa += (a[i] - ma) ** 2
		bb += (b[i] - mb) ** 2
	return ab / sqrt(maxf(aa * bb, 0.000001))


## Two centimetres a step, still air: parallax is small, a level that switches is not.
func _pop() -> void:
	await begin("meadow")
	var place := arg(2, "wood")
	if place == "wood":
		await paint_cover(Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND)
	elif place == "flowers":
		await paint_cover(Rect2(-192, -192, 384, 384), TerrainBrush.Mix.FLOWERS)
	else:
		await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
		for i in 12:
			build_on(lots()[0], custom(i))
	free_camera()
	var start := Vector2(0, 30)
	if place == "street":
		var home := lane.registry.get_all()[0].transform
		var out := home.origin + home.basis * Vector3(0, 0, -12)
		start = Vector2(out.x, out.z)
	var ahead := Vector2(0, -1) if place != "street" else Vector2(1, 0)
	var lots_of: Array[float] = []
	var top: Array = []
	var a: Image = null
	var b: Image = null
	var ab := PackedFloat32Array()
	var last := PackedFloat32Array()
	wind.set_process(false)
	for i in 1500:
		var p := start + ahead * i * 0.02
		var h := TerrainService.get_height_at(start.x, start.y) + 1.7
		var look_to := p + ahead * 30.0
		camera.look_at_from_position(Vector3(p.x, h, p.y), Vector3(look_to.x, h + 0.6, look_to.y))
		if i == 0:
			await settle()
		var now := await world_image()
		if b != null:
			var step := blocks(b, now)
			if not ab.is_empty() and not last.is_empty():
				var pop := 0.0
				var where := 0
				for k in step.size():
					var jump := ab[k] - maxf(last[k], step[k])
					if jump > pop:
						pop = jump
						where = k
				lots_of.append(pop)
				top.append([pop, i - 1, where])
				if pop > 12.0 and top.filter(func(r: Array) -> bool: return r[0] >= pop).size() <= 3:
					var box := Rect2i(clampi(where % 50 * 32 - 144, 0, now.get_width() - 320), clampi(where / 50 * 32 - 74, 0, now.get_height() - 180), 320, 180)
					var pair := Image.create(644, 180, false, a.get_format())
					pair.blit_rect(a, box, Vector2i.ZERO)
					pair.blit_rect(b, box, Vector2i(324, 0))
					pair.save_png("%s/pop_%s_%04d.png" % [out_dir, place, i - 1])
			last = ab
			ab = step
		a = b
		b = now
	top.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	print("RESULT pop | %s | lone jump of a 32 px block per 2 cm step: p50 %.1f p95 %.1f p99 %.1f max %.1f of 255 | over 12: %d of 1500 | worst %s" % [place,
		pct(lots_of, 0.5), pct(lots_of, 0.95), pct(lots_of, 0.99), pct(lots_of, 1.0), lots_of.filter(func(v: float) -> bool: return v > 12.0).size(), top.slice(0, 5)])
	await shot("pop_%s_end" % place)


func blocks(a: Image, b: Image) -> PackedFloat32Array:
	var x := a.duplicate() as Image
	var y := b.duplicate() as Image
	x.convert(Image.FORMAT_L8)
	y.convert(Image.FORMAT_L8)
	var p := x.get_data()
	var q := y.get_data()
	var w := x.get_width()
	var out := PackedFloat32Array()
	out.resize(50 * 28)
	for r in range(0, mini(x.get_height(), 896), 4):
		for c in range(0, mini(w, 1600), 4):
			out[r / 32 * 50 + c / 32] += absi(p[r * w + c] - q[r * w + c]) / 64.0
	return out


func _biome() -> void:
	var biome := arg(2)
	await begin(biome, arg(3, "road"))
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	for i in 8:
		build_on(lots()[0], custom(i))
	await settle()
	eye = Vector3(0, 30, 60)
	clean("%s, %s border" % [biome, arg(3, "road")])
	free_camera()
	var home := lane.registry.get_all()[0].transform
	for view: Array in [["street", home * Vector3(9, 0, -14), 1.7, home * Vector3(0, 1, 0)], ["lawn", Vector3(0, 0, 20), 1.7, Vector3(0, 0, 0)], ["above", Vector3(0, 0, 175), 90.0, Vector3(0, 0, 60)], ["edge", Vector3(150, 0, 150), 25.0, Vector3(200, 0, 200)]]:
		var from: Vector3 = view[1]
		from.y = maxf(TerrainService.get_height_at(from.x, from.z), 0.0) + view[2]
		var to: Vector3 = view[3]
		to.y += TerrainService.get_height_at(to.x, to.z) if view[0] == "lawn" else 0.0
		camera.look_at_from_position(from, to)
		await settle()
		await shot("biome_%s_%s_%s" % [biome, arg(3, "road"), view[0]])


## Pause, look from several places, open and leave the builder, change modes, resume.
func _pause() -> void:
	await start_sandbox(false)
	parts()
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(90_000_000)
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	build_on(lots()[0], cottage())
	await settle()
	GameClock.set_speed(0)
	await frames(10)
	var canon := func() -> String: return _canon({"b": lane.registry.save_state(), "p": parcels.save_state(), "t": TerrainService.get_canvas().save_state(), "e": EconomyManager.save_state(), "c": GameClock.save_state(), "d": GameState.district_uid})
	var was: String = canon.call()
	var phase := wind.visual_time
	var rts := main.get_node("%RTSCamera3D") as RTSCamera3D
	var home := lane.registry.get_all()[0]
	for i in 12:
		rts.set_view(home.transform.origin, i * 30.0, 12.0 + i * 5.0, 8.0 + i * i * 2.0)
		await frames(20)
	for mode in [&"landscape", &"build", &"community", &"settings"]:
		EventBus.action_requested.emit(StringName("mode:%s" % mode), null)
		GameState.set_mode({&"landscape": GameState.Mode.LANDSCAPE, &"build": GameState.Mode.BUILD, &"community": GameState.Mode.COMMUNITY, &"settings": GameState.Mode.SETTINGS}[mode])
		await frames(20)
	var before := wind.gust_at(Vector2.ZERO)
	var builder := lane.open_builder(home)
	await frames(40)
	check(wind.gust_at(Vector2.ZERO) != before, "the wind goes on in the builder")
	builder.close()
	builder = lane.open_builder()
	await frames(40)
	await shot("pause_stage")
	builder.close()
	await frames(20)
	check(wind.visual_time > phase + 3.0, "paused for %.1f s of wind" % (wind.visual_time - phase))
	check(canon.call() == was, "money, clock, buildings, lots and ground are byte for byte the same")
	GameClock.set_speed(1)
	await get_tree().create_timer(1.0).timeout
	check(var_to_str(GameClock.save_state()) != "" and GameClock.speed_index == 1, "running again")
	var motion := wind.get_motion()
	GameClock.set_speed(3)
	await get_tree().create_timer(0.5).timeout
	check(is_equal_approx(wind.get_motion(), motion), "game speed does not change the wind")


## Cottage from all sides, still air: how much the picture flickers with the ground cover
## and without it. Then the same cottage in a dusk made by hand: the game has one sun.
func _orbit() -> void:
	await begin("meadow")
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	build_on(lots()[0], cottage())
	free_camera()
	wind.set_process(false)
	var home := lane.registry.get_all()[0].transform.origin
	for shown: bool in [true, false]:
		cover.visible = shown
		var flicker: Array[float] = []
		var a: Image = null
		var b: Image = null
		for i in 240:
			var turn := i * 0.0015
			camera.look_at_from_position(home + Vector3(sin(turn) * 18.0, 6.0, cos(turn) * 18.0), home + Vector3(0, 1, 0))
			if i == 0:
				await settle()
			var now := await world_image()
			now.convert(Image.FORMAT_L8)
			if a != null:
				var x := a.get_data()
				var y := b.get_data()
				var z := now.get_data()
				var sum := 0.0
				var n := 0
				for k in range(0, x.size(), 37):
					# there and back again: what motion does not do
					var there := y[k] - x[k]
					var back := z[k] - y[k]
					if there * back < 0:
						sum += minf(absf(there), absf(back))
					n += 1
				flicker.append(sum / n)
			a = b
			b = now
		print("RESULT shimmer | cover %s | there-and-back per pixel p50 %.2f p95 %.2f of 255" % [shown, pct(flicker, 0.5), pct(flicker, 0.95)])
	cover.visible = true
	for i in 8:
		var turn := i * TAU / 8
		camera.look_at_from_position(home + Vector3(sin(turn) * 18.0, 5.0, cos(turn) * 18.0), home + Vector3(0, 1.5, 0))
		await settle()
		if i % 3 == 0:
			await shot("orbit_%d" % i)
	var suns := main.find_children("*", "DirectionalLight3D", true, false)
	for sun: DirectionalLight3D in suns:
		sun.light_energy *= 0.35
		sun.light_color = Color(1.0, 0.55, 0.32)
		sun.rotation_degrees.x = -9.0
	for one: WorldEnvironment in main.find_children("*", "WorldEnvironment", true, false):
		one.environment.ambient_light_energy *= 0.4
		one.environment.background_energy_multiplier *= 0.35
	await settle()
	await shot("dusk_simulated")


## Everything that grows on junctions and on the turning heads of dead ends.
func _heads() -> void:
	await begin("meadow")
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	build_on(lots()[0], cottage())
	var count := func(what: String) -> void:
		var network := RoadService.get_network()
		for node in network.get_nodes():
			var incident: Array[RoadSegment] = []
			for id in node.segment_ids:
				incident.append(network.get_segment(id))
			if not RoadIntersectionBuilder.needs_slab(node, incident):
				continue
			var pavement: PackedVector2Array = RoadIntersectionBuilder.plan(node, incident).get("pavement", PackedVector2Array())
			var head := RoadIntersectionBuilder.turnaround_curb(node, incident)
			if pavement.size() < 3 and head <= 0.0:
				continue
			var at := node.get_position_2d()
			eye = ground(at.x, at.y) + Vector3(0, 15, 0)
			cover.flush(eye)
			var seen := 0
			for key: Vector2i in cover._tiles:
				var tile := cover.get_tile_plants(key)
				for kind: StringName in tile:
					var data := tile[kind] as PackedFloat32Array
					for i in range(0, data.size(), 16):
						var p := Vector2(data[i + 3], data[i + 11])
						if p.distance_to(at) < head - 0.1 or (pavement.size() > 2 and Geometry2D.is_point_in_polygon(p, pavement)):
							seen += 1
			var trees := 0
			for key: Vector2i in plants._tiles:
				if plants._tiles[key] == null:
					continue
				var spots := {}
				for one in (plants._tiles[key] as Node).find_children("*", "MultiMeshInstance3D", true, false):
					var mesh := (one as MultiMeshInstance3D).multimesh
					for i in mesh.instance_count:
						var o := mesh.get_instance_transform(i).origin
						if Vector2(o.x, o.z).distance_to(at) < head - 0.1 or (pavement.size() > 2 and Geometry2D.is_point_in_polygon(Vector2(o.x, o.z), pavement)):
							spots[o.snapped(Vector3(0.05, 100, 0.05))] = true
				trees += spots.size()
			print("RESULT heads | %s | node at %s, %d streets, turning head %.1f m: %d ground plants, %d painted plants on the paving" % [what, at.snapped(Vector2.ONE), incident.size(), head, seen, trees])
	count.call("untouched")
	await paint_cover(Rect2(-190, 40, 380, 150), TerrainBrush.Mix.WOODLAND)
	await settle()
	count.call("woodland painted over the streets")
	free_camera()
	for node in RoadService.get_network().get_nodes():
		if node.turnaround_m > 0.0:
			var at := node.get_position_2d()
			camera.look_at_from_position(ground(at.x + 16, at.y + 16) + Vector3(0, 11, 0), ground(at.x, at.y))
			await settle()
			await shot("head_painted")
			break
