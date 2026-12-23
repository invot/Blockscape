extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## All seven surfaces on lawn and on a slope, crossings, a sidewalk, a door with its steps,
## one surface after another on one path, ground restoration, save and reload.

var camera: Camera3D
var canvas: TerrainCanvas
var network: RoadNetwork


func photo(name: String, eye: Vector3, at: Vector3) -> void:
	eye.y += canvas.get_height_at(eye.x, eye.z)
	at.y += canvas.get_height_at(at.x, at.z)
	camera.look_at_from_position(eye, at)
	await frames(90)
	var picture := (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()
	picture.resize(1280, int(1280.0 * picture.get_height() / picture.get_width()), Image.INTERPOLATE_LANCZOS)
	picture.save_jpg(OS.get_environment("BM_OUT") + "/%s.jpg" % name, 0.8)
	print("INFO shot ", name)


func lay(grips: Array, surface: StringName, more := {}) -> bool:
	var request := {"grips": PackedVector2Array(grips), "surface": surface, "width": 1.6, "curved": true}
	request.merge(more, true)
	var plan := PathPlan.stroke(network, request)
	if not plan["ok"]:
		print("INFO refused %s: %s" % [surface, plan["reason"]])
		return false
	return CommandStack.commit(RoadCommand.new(network, plan))


func ground() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for z in range(-190, 191, 2):
		for x in range(-190, 191, 2):
			out.append(canvas.get_drawn_height_at(x + 0.3, z + 0.7))
			out.append(TerrainService.get_surface_height_at(x + 0.3, z + 0.7))
	return out


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	network = RoadService.get_network()
	await add_community(Rect2(60, 60, 100, 100), Vector2(18, 28))
	# A hill: 12 % up, a top, and bumps.
	var side := canvas.get_resolution()
	var heights := canvas.get_height_region(Rect2i(0, 0, side, side))
	for z in side:
		for x in side:
			var p := canvas.pixel_to_world(x, z)
			var up := smoothstep(-60.0, -20.0, -absf(p.x + 100.0)) * smoothstep(-60.0, -10.0, -absf(p.y))
			heights[z * side + x] += up * (4.8 + 0.12 * sin(p.x * 0.9) * cos(p.y * 0.7))
	canvas.set_height_region(Rect2i(0, 0, side, side), heights)
	await frames(60)
	camera = Camera3D.new()
	camera.fov = 45
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	var bare := ground()

	var flat := Vector2(0, -60)
	for i in 7:
		var z := i * 4.0
		check(lay([flat + Vector2(-12, z), flat + Vector2(-4, z + 1.2), flat + Vector2(4, z - 1.2), flat + Vector2(12, z)],
			PathSurfaces.IDS[i], {"widths": PackedFloat32Array([1.0, 2.2, 1.4, 1.8])}), "lawn: %s" % PathSurfaces.IDS[i])
		check(lay([Vector2(-158, -14 + z), Vector2(-140, -13 + z), Vector2(-120, -15 + z), Vector2(-100, -14 + z)], PathSurfaces.IDS[i]), "slope: %s" % PathSurfaces.IDS[i])
	await photo("look_lawn", Vector3(0, 17, -16), Vector3(0, 0, -47))
	for i in 7:
		await photo("look_eye_%s" % PathSurfaces.IDS[i], Vector3(-7, 1.7, -60 + i * 4 + 3.2), Vector3(-1, 0, -60 + i * 4))
	await photo("look_slope", Vector3(-158, 12, 28), Vector3(-134, 0, -2))
	check(lay([flat + Vector2(0, -5), flat + Vector2(0, 29)], &"concrete", {"curved": false}), "one across all seven")
	await photo("look_cross", Vector3(8, 7, -40), Vector3(0, 0, -48))
	await photo("look_cross_near", Vector3(4, 2.2, -39), Vector3(0, 0, -44))
	await photo("look_joint", Vector3(2.4, 1.4, -37.6), Vector3(0, 0, -39.6))

	# To a door and to the sidewalk.
	var lot := lots()[0]
	var home := build_on(lot, cottage())
	check(home != null, "a cottage")
	await frames(60)
	var door := PathDoors.of(home)[0]
	var at: Vector2 = door["at"]
	var out: Vector2 = door["normal"]
	var street := network.nearest_street(at, 60.0)
	var gate: Vector2 = street["point"]
	print("INFO door ", at, " looks ", out, " street ", gate, " floor ", home.transform.origin.y)
	check(lay([at, at + out * 3.0, gate], &"brick", {"width": 1.4, "curved": false}), "from the door to the street")
	var private := network.get_segments().filter(func(s: RoadSegment) -> bool: return not s.lot_id.is_empty())
	check(private.size() == 1, "it is a garden path")
	check(PathDoors.is_reached(at), "it reaches the door")
	await frames(120)
	var beside := out.orthogonal()
	var eye := at + out * 9.0 + beside * 5.0
	await photo("look_door", Vector3(eye.x, 3.0, eye.y), Vector3(at.x + out.x * 2, 0.3, at.y + out.y * 2))
	var edge := gate - (gate - at).normalized() * network.get_segment(street["segment_id"]).get_total_width() * 0.5
	eye = edge + out * 2.2 + beside * 1.6
	await photo("look_joint_sidewalk", Vector3(eye.x, 1.7, eye.y), Vector3(edge.x, 0.2, edge.y))
	var middle := gate - (gate - at).normalized() * 7.0
	eye = middle + beside * 5.0 - out * 2.0
	await photo("look_sidewalk", Vector3(eye.x, 2.0, eye.y), Vector3(middle.x, 0, middle.y))

	# Save, reload, and look again.
	var state := network.capture_state()
	var seen := ground()
	var path := "user://bm51_probe.res"
	check(SaveService.save_to(path) == OK, "saved")
	check(SaveService.load_from(path) == OK, "loaded")
	await frames(240)
	network = RoadService.get_network()
	canvas = TerrainService.get_canvas()
	check(str(network.capture_state()) == str(state), "the same graph after a reload")
	var again := ground()
	var worst := 0.0
	for i in seen.size():
		worst = maxf(worst, absf(seen[i] - again[i]))
	check(worst < 0.002, "the same ground after a reload: %.4f m" % worst)
	await photo("look_reloaded", Vector3(8, 7, -40), Vector3(0, 0, -48))

	# Erase all paths: the bare ground comes back.
	while true:
		var left := network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_surfaced())
		if left.is_empty():
			break
		if not CommandStack.commit(RemoveRoadCommand.new(network, left[0].id)):
			check(false, "a piece could not be erased")
			break
	await frames(120)
	var after := ground()
	worst = 0.0
	var where := 0
	for i in bare.size():
		var x := -190 + 2 * ((i / 2) % 191)
		var z := -190 + 2 * ((i / 2) / 191)
		if x > 55 and z > 55:
			continue # the cottage levelled its lot
		if absf(bare[i] - after[i]) > worst:
			worst = absf(bare[i] - after[i])
			where = i
	check(worst < 0.0005, "the bare ground is back: %.5f m" % worst)
	await photo("look_erased", Vector3(8, 7, -40), Vector3(0, 0, -48))
