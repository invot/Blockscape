extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## The real provider: paths drawn with RoadCommand on the shared CommandStack in the running game.
## Pictures, ten replacements, one crossing removed, everything undone, old picture back.

var camera: Camera3D
var canvas: TerrainCanvas
var network: RoadNetwork


func photo(name: String, eye: Vector3, at: Vector3) -> void:
	eye.y = canvas.get_height_at(eye.x, eye.z) + eye.y
	at.y = canvas.get_height_at(at.x, at.z) + at.y
	camera.look_at_from_position(eye, at)
	await frames(100)
	var picture: Image = (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()
	picture.resize(1280, int(1280.0 * picture.get_height() / picture.get_width()))
	picture.save_jpg(OS.get_environment("BM_OUT") + "/%s.jpg" % name, 0.85)
	print("RESULT shot ", name)


func lay(grips: Array, surface: StringName, width := 1.4, curved := true) -> bool:
	var plan := PathPlan.stroke(network, {"grips": PackedVector2Array(grips), "surface": surface, "width": width, "curved": curved})
	if not plan["ok"]:
		print("INFO refused %s: %s" % [surface, plan.get("reason", "?")])
		return false
	var began := Time.get_ticks_usec()
	var ok := CommandStack.commit(RoadCommand.new(network, plan))
	print("INFO laid %s: %s, commit %.1f ms" % [surface, ok, (Time.get_ticks_usec() - began) / 1000.0])
	return ok


## Everything a player could see or stand on, over the whole district.
func print_of_ground() -> int:
	var values := PackedFloat32Array()
	for z in range(-190, 191, 2):
		for x in range(-190, 191, 2):
			for step: float in [0.0, 0.7]:
				values.append(canvas.get_drawn_height_at(x + step, z + step))
				values.append(TerrainService.get_surface_height_at(x + step, z + step))
	return hash(values)


## Time every listener of a signal: name -> milliseconds since the last look.
var spent := {}


func time_listeners(source: Signal) -> void:
	for link: Dictionary in source.get_connections():
		var target: Callable = link["callable"]
		var object: Object = target.get_object()
		var script: Script = object.get_script() if object != null else null
		var label := "%s:%s %s" % [source.get_name(), script.resource_path.get_file() if script != null else "?", target.get_method()]
		source.disconnect(target)
		var arguments := 1 if source.get_name() == &"surfaces_changed" or source.get_name() == &"changed" else 0
		var timed := func(a: Variant = null) -> void:
			var began := Time.get_ticks_usec()
			if arguments == 1:
				target.call(a)
			else:
				target.call()
			spent[label] = float(spent.get(label, 0.0)) + (Time.get_ticks_usec() - began) / 1000.0
		source.connect(timed)


## Ground plants and painted plants whose root stands on a path's walkable part.
func count_plants(what: String) -> void:
	var plants: LandscapePlants = main.find_children("LandscapePlants", "", true, false)[0]
	var rows: Array[Dictionary] = ribbons_of()
	var on := func(p: Vector2, margin: float) -> StringName:
		for row in rows:
			if row["bridge"] or not (row["area"] as Rect2).has_point(p):
				continue
			var line: PackedVector2Array = row["points"]
			if (p - line[0]).dot(line[1] - line[0]) < 0.0 or (p - line[-1]).dot(line[-2] - line[-1]) < 0.0:
				continue # beyond a square end
			for i in line.size() - 1:
				if Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]).distance_to(p) < row["half_widths"][i] - margin:
					return row["surface"]
		return &""
	var ground := {}
	var painted := {}
	for spot: Vector2 in [Vector2(12, 4), Vector2(-40, 0), Vector2(10, -90)]:
		plants.cover.flush(Vector3(spot.x, canvas.get_height_at(spot.x, spot.y) + 5, spot.y))
		for key: Vector2i in plants.cover._tiles:
			var tile: Dictionary = plants.cover.get_tile_plants(key)
			for kind: StringName in tile:
				var data := tile[kind] as PackedFloat32Array
				for i in range(0, data.size(), 16):
					var hit: StringName = on.call(Vector2(data[i + 3], data[i + 11]), 0.05)
					if hit in [&"brick", &"concrete", &"flagstone"]:
						var spot_at := Vector2(data[i + 3], data[i + 11])
						var piece: Object = canvas.relief._built_at(canvas.relief.quad_of(spot_at))[0]
						print("INFO %s at %s on %s, %.2f m inside its edge, tile dirty %s busy %s" % [kind, spot_at, hit, PathRelief._inside(spot_at, piece).x, plants.cover._tiles[key].dirty, plants.cover._tiles[key].task >= 0])
					if hit != &"":
						ground[hit] = int(ground.get(hit, 0)) + 1
	for key: Vector2i in plants._tiles:
		if plants._tiles[key] == null:
			continue
		for one in (plants._tiles[key] as Node).find_children("*", "MultiMeshInstance3D", true, false):
			var mesh := (one as MultiMeshInstance3D).multimesh
			for i in mesh.instance_count:
				var o := mesh.get_instance_transform(i).origin
				var hit: StringName = on.call(Vector2(o.x, o.z), 0.05)
				if hit in [&"brick", &"concrete", &"flagstone"]:
					print("INFO painted at %s on %s, cleared %s, tile at %s dirty %s" % [o, hit, canvas.relief.clears(Vector2(o.x, o.z), 0.0, LandscapePlants._path_chance(Vector2(o.x, o.z))), one.global_position, plants._dirty.has(key)])
				if hit != &"":
					painted[hit] = int(painted.get(hit, 0)) + 1
	print("RESULT plants on paths, %s: ground %s, painted %s" % [what, ground, painted])


func ribbons_of() -> Array[Dictionary]:
	return (ServiceLocator.get_service(&"path_surfaces") as PathRibbons).get_ribbons(GridManager.get_bounds())


func settle() -> void:
	await frames(3)
	while canvas.has_dirty_chunks():
		await frames(1)
	await frames(5)


func run() -> void:
	await start_sandbox()
	canvas = TerrainService.get_canvas()
	network = RoadService.get_network()
	var ribbons: Object = ServiceLocator.get_service(&"path_surfaces")
	check(ribbons is PathRibbons, "the real provider is registered")
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	var side := canvas.get_resolution()
	var values := canvas.get_height_region(Rect2i(0, 0, side, side))
	for z in side:
		for x in side:
			var at := canvas.pixel_to_world(x, z)
			var free := smoothstep(35.0, 15.0, at.y) * smoothstep(180.0, 150.0, absf(at.x)) * smoothstep(-180.0, -150.0, at.y)
			values[z * side + x] += free * (clampf((-10.0 - at.x) * 0.2, 0.0, 14.0) \
					+ (sin(at.x * 0.9) * cos(at.y * 0.8) * 0.25 + sin(at.x * 0.31 + at.y * 0.4) * 0.5 + 0.8) * smoothstep(20.0, 60.0, -at.y))
	canvas.set_height_region(Rect2i(0, 0, side, side), values)
	canvas.flush_all()
	var house := build_on(lots()[4], cottage())
	await settle()
	camera = Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	var clean := print_of_ground()
	var grade := hash(canvas.get_height_region(Rect2i(0, 0, side, side)))
	var undo_from := CommandStack.get_undo_count()
	var ids := PathSurfaces.IDS
	if arg(1) == "times":
		time_listeners(EventBus.road_network_changed)
		time_listeners(ribbons.surfaces_changed)
		time_listeners(canvas.relief.changed)
	# All seven on the flat, one gravel and one dirt path across them.
	for i in ids.size():
		lay([Vector2(0, -8 + i * 4), Vector2(12, -6 + i * 4), Vector2(24, -8 + i * 4)], ids[i])
	lay([Vector2(7, -14), Vector2(7, 22)], PathSurfaces.GRAVEL)
	lay([Vector2(17, -14), Vector2(17, 22)], PathSurfaces.DIRT)
	# Slope in the west, bumps in the north.
	for spot: Vector2 in [Vector2(-40, 0), Vector2(10, -90)]:
		lay([spot + Vector2(-10, -4), spot, spot + Vector2(10, -4)], PathSurfaces.DIRT)
		lay([spot + Vector2(-10, 3), spot + Vector2(10, 2)], PathSurfaces.GRAVEL)
		lay([spot + Vector2(-6, -9), spot + Vector2(-5, 8)], PathSurfaces.BRICK)
		lay([spot + Vector2(4, -9), spot + Vector2(3, 8)], PathSurfaces.DIRT)
	# To a door and to a sidewalk.
	if house != null:
		var lot := lots()[0]
		print("INFO house ", house.id, " rows before ", ribbons.get_ribbons(GridManager.get_bounds()).size())
	await settle()
	var laid := CommandStack.get_undo_count() - undo_from
	print("RESULT %d paths laid, %d rows" % [laid, ribbons.get_ribbons(GridManager.get_bounds()).size()])
	check(hash(canvas.get_height_region(Rect2i(0, 0, side, side))) == grade, "the stored ground is untouched")
	var meshes: Node = main.find_children("*", "PathMeshes", true, false)[0]
	await frames(60)
	for name: String in meshes._shown:
		var slot: Dictionary = meshes._shown[name]
		if slot["task"] >= 0 or slot["node"] == null:
			print("INFO stuck mesh %s: task %d, node %s, wanted %s" % [name, slot["task"], slot["node"], not slot["wanted"].is_empty()])
	for label: String in spent:
		print("INFO per stroke %6.1f ms  %s" % [spent[label] / maxi(laid, 1), label])
	if arg(1) == "times":
		return
	if arg(1) == "plants":
		camera.look_at_from_position(Vector3(3, 2, 20), Vector3(11, 0, 8))
		count_plants("untouched, camera just moved")
		while not (main.find_children("LandscapePlants", "", true, false)[0] as LandscapePlants).cover.is_settled():
			await frames(1)
		await frames(30)
		count_plants("untouched, settled")
		await photo("real_stepping", Vector3(10.5, 1.2, 3), Vector3(13, 0, 1.6))
		paint_cover(Rect2(-6, -16, 40, 42), TerrainBrush.Mix.WOODLAND)
		paint_cover(Rect2(-54, -14, 28, 28), TerrainBrush.Mix.FLOWERS)
		await frames(200)
		count_plants("woodland and flowers painted over them")
		return
	await photo("real_flat_builder", Vector3(12, 20, 30), Vector3(12, 0, 4))
	await photo("real_flat_eye", Vector3(3, 1.7, -13), Vector3(11, 0, -3))
	count_plants("untouched")
	await photo("real_flat_low", Vector3(9.5, 0.6, -10), Vector3(6, 0, -3))
	await photo("real_slope", Vector3(-32, 1.7, 9), Vector3(-42, 0, -1))
	await photo("real_slope_builder", Vector3(-35, 16, 20), Vector3(-40, 0, 0))
	await photo("real_bumps", Vector3(18, 1.7, -80), Vector3(9, 0, -91))
	await photo("real_district", Vector3(0, 140, 110), Vector3(0, 0, -10))
	paint_cover(Rect2(-6, -16, 40, 42), TerrainBrush.Mix.WOODLAND)
	paint_cover(Rect2(-54, -14, 28, 28), TerrainBrush.Mix.FLOWERS)
	await frames(200)
	count_plants("woodland and flowers painted over them")
	await photo("real_wood", Vector3(2, 1.7, 24), Vector3(9, 0, 10))
	# Ten replacements of the first dirt path: no sinking.
	var first := network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_path() and s.profile.surface == PathSurfaces.DIRT)[0] as RoadSegment
	var before := print_of_ground()
	var swaps := CommandStack.get_undo_count()
	var path_id := first.path_id
	for i in 10:
		var plan := PathPlan.replace(network, path_id, PathSurfaces.GRAVEL if i % 2 == 0 else PathSurfaces.DIRT, &"")
		if not plan["ok"] or not CommandStack.commit(RoadCommand.new(network, plan)):
			check(false, "replacement %d: %s" % [i, plan.get("reason", "refused")])
	print("INFO replacements on the stack: ", CommandStack.get_undo_count() - swaps)
	check(print_of_ground() == before, "ten replacements leave the same ground")
	while CommandStack.get_undo_count() > undo_from:
		CommandStack.undo()
	await settle()
	check(ribbons.get_ribbons(GridManager.get_bounds()).is_empty(), "no ribbon is left")
	check(print_of_ground() == clean, "undo restores every height")
	await photo("real_undone", Vector3(12, 20, 30), Vector3(12, 0, 4))
	while CommandStack.can_redo():
		CommandStack.redo()
	check(print_of_ground() == before, "redo brings them back")
