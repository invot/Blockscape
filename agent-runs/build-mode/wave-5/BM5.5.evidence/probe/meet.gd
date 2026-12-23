extends "mix.gd"
## Paths against everything else: streets, houses, garages, driveways, terrain, water, slopes,
## bridges, zoning drafts, decor. Pictures from eye level, the builder's distance and high up.

var camera: Camera3D


func run() -> void:
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: _last_notice = str(n.get("text", "")))
	await begin("meadow")
	await add_community(Rect2(-90, 20, 180, 150), Vector2(26, 34))
	_slope(0.03)
	await frames(60)
	network = RoadService.get_network()
	root = main.find_children("*", "RoadRoot", true, false)[0]
	CommandStack.clear()
	camera = Camera3D.new()
	camera.fov = 45
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	await calm()
	history = [world()]
	await _crossing_streets()
	await _houses()
	await _streets()
	await _terrain()
	await _drafts()
	await audit("at the end")
	while CommandStack.get_undo_count() > 0:
		if not CommandStack.undo():
			fault("undo refused at %d: %s" % [CommandStack.get_undo_count(), _last_notice])
			break
	await calm()
	compare(history[0], world(), "everything undone")
	print("RESULT meet: %d faults" % faults)


func lay(what: String, grips: Array, surface: StringName, more := {}) -> Dictionary:
	var request := {"grips": PackedVector2Array(grips), "surface": surface, "width": 1.6, "curved": false}
	request.merge(more, true)
	var plan := PathPlan.stroke(network, request)
	var said := str(plan["reason"])
	var built := false
	if plan["ok"]:
		_last_notice = ""
		built = CommandStack.commit(RoadCommand.new(network, plan))
	print("INFO lay %s: plan %s %s | built %s %s" % [what, plan["ok"], said, built, "" if built else _last_notice])
	if plan["ok"] and not built:
		fault("%s: shown as possible for %d cents, then refused: %s" % [what, plan["charge_cents"], _last_notice])
	await calm()
	return {"built": built, "plan": plan}


func photo(name: String, eye: Vector3, at: Vector3) -> void:
	eye.y += TerrainService.get_height_at(eye.x, eye.z)
	at.y += TerrainService.get_height_at(at.x, at.z)
	camera.look_at_from_position(eye, at)
	await frames(80)
	var picture := (main.get_node("%WorldViewport") as SubViewport).get_texture().get_image()
	picture.resize(1100, int(1100.0 * picture.get_height() / picture.get_width()), Image.INTERPOLATE_LANCZOS)
	picture.save_jpg(OS.get_environment("BM_OUT") + "/%s.jpg" % name, 0.78)


func main_street() -> RoadSegment:
	var best: RoadSegment = null
	for s in network.get_segments():
		if s.profile != null and not s.profile.is_path() and (best == null or s.get_length() > best.get_length()):
			best = s
	return best


## From every place across a street to every other side, straight and slanted.
func _crossing_streets() -> void:
	var street := main_street()
	var half := street.get_total_width() * 0.5
	var p := street.sample_point(street.get_length() * 0.5)
	var t := street.sample_tangent(street.get_length() * 0.5)
	var c := Vector2(p.x, p.z)
	var along := Vector2(t.x, t.z).normalized()
	var side := along.orthogonal()
	if TerrainService.get_height_at((c + side * 30).x, (c + side * 30).y) < 0.5 or not parcels.parcels_intersecting_polygon(PackedVector2Array([c + side * 8, c + side * 12, c + side * 12 + along])).is_empty():
		side = -side
	print("INFO street ", street.profile.profile_id, " half ", half, " at ", c, " side ", side)
	var n := 0
	for slant in [0.0, 0.3, 0.8, 2.0, 5.0]:
		for start: float in [half - 0.4, half - 1.5, half * 0.5, 0.6]:
			var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([c - side * start, c + along * slant + side * (half + 6)]), "surface": &"brick", "width": 1.6, "curved": false})
			var was := world() if plan["ok"] else {}
			var built := false
			_last_notice = ""
			if plan["ok"]:
				built = CommandStack.commit(RoadCommand.new(network, plan))
				if not built:
					n += 1
				else:
					CommandStack.undo()
					await calm()
					compare(was, world(), "across the street, undone")
			print("INFO start %.1f m before the middle, slant %.1f: ok %s built %s stops %d %s%s" % [start, slant, plan["ok"], built, (plan.get("stops", []) as Array).size(), plan["reason"], _last_notice])
	if n > 0:
		fault("%d of 20 paths across a street were shown as possible and refused on release" % n)
	CommandStack.clear()


func _houses() -> void:
	var free := big_lots()
	var lot := free[0]
	# A path first, then the house over it.
	var c := lot.get_centroid()
	var street := network.nearest_street(c, 80.0)
	var gate: Vector2 = street["point"]
	var way := (c - gate).normalized()
	await lay("private, over the later house", [c + way * 10, gate], &"brick")
	var pieces := network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_surfaced())
	check(pieces.size() == 1 and not (pieces[0] as RoadSegment).lot_id.is_empty(), "it is a garden path")
	var before := world()
	var request := estate(lot)
	var quote := accept(request)
	print("INFO house over a path: ", quote["can_apply"], " ", quote["reason"], quote.get("codes"))
	if bool(quote["can_apply"]):
		check(CommandStack.commit(BuildingProperty.command(request)), "house, garage and shed on the lot with the path")
		await calm()
		var home := lane.registry.get_instance(parcels.get_buildings_for(lot.id)[0])
		var walls := home.get_footprint_world()
		var inside := 0
		for row in root.ribbons.get_ribbons(GridManager.get_bounds()):
			for q: Vector2 in row["points"]:
				inside += int(Geometry2D.is_point_in_polygon(q, walls) and Geometry2D.get_closest_point_to_segment(q, walls[0], walls[1]).distance_to(q) > 0.3)
		print("INFO path points inside the house: ", inside)
		await audit("house over a path")
		var out := (gate - c).normalized()
		var beside := out.orthogonal()
		var e := c + out * 14 + beside * 6
		await photo("house_on_path", Vector3(e.x, 2.0, e.y), Vector3(c.x, 1.0, c.y))
		e = c + out * 16 + beside * 16
		await photo("house_on_path_high", Vector3(e.x, 18.0, e.y), Vector3(c.x, 0.0, c.y))
		CommandStack.undo()
		await calm()
		compare(before, world(), "house over a path, undone")
		CommandStack.redo()
		await calm()
		# The door to the pavement.
		for door: Dictionary in PathDoors.of(home):
			var at: Vector2 = door["at"]
			var near: Vector2 = network.nearest_street(at, 80.0)["point"]
			var done := await lay("door to street", [at, at + (door["normal"] as Vector2) * 2.0, near], &"flagstone", {"width": 1.2})
			if done["built"]:
				check(PathDoors.is_reached(at), "the path reaches the door")
				e = at + (door["normal"] as Vector2) * 5.0 + (door["normal"] as Vector2).orthogonal() * 3.0
				await photo("door_path", Vector3(e.x, 1.8, e.y), Vector3(at.x, 0.3, at.y))
			break
		# Move the house to the next lot: the old path stays in one piece, no hole.
		var target := free[1]
		var spot := target.get_centroid() + Vector2(-8, 0).rotated(turn_of(target))
		var move := {"kind": &"relocate", "building_id": home.id, "transform": Transform3D(home.transform.basis, ground(spot.x, spot.y)), "parcel_id": target.id, "from_parcel_id": home.parcel_id, "registry": lane.registry, "terrain": TerrainService}
		quote = accept(move)
		before = world()
		if bool(quote["can_apply"]) and CommandStack.commit(BuildingProperty.command(move)):
			await calm()
			await audit("house moved away")
			CommandStack.undo()
			await calm()
			compare(before, world(), "move away, undone")
			CommandStack.redo()
			await calm()
		else:
			print("INFO move refused: ", quote["reason"])
	# Paths that should be refused.
	var other := free[2].get_centroid()
	await lay("over two lots", [c, other], &"concrete")
	for home in lane.registry.get_all():
		var h := Vector2(home.transform.origin.x, home.transform.origin.z)
		var r: Dictionary = await lay("through a house", [h + Vector2(0, 0.5), h + Vector2(1.5, 9)], &"dirt")
		check(not r["built"], "no path through a house")
		break


func _streets() -> void:
	var before := world()
	var count := CommandStack.get_undo_count()
	# A long public path in the open, then a street over it, then another path over both.
	await lay("long boardwalk", [Vector2(-70, -60), Vector2(-30, -55), Vector2(20, -62), Vector2(70, -55)], &"boardwalk", {"curved": true})
	await lay("long gravel", [Vector2(-70, -48), Vector2(-30, -44), Vector2(20, -50), Vector2(70, -44)], &"gravel", {"curved": true})
	for kind: StringName in [&"street", &"walkway"]:
		var x := -10.0 if kind == &"street" else 32.0
		var plan := network.plan_placement(&"", ground(x, -85), ground(x + 4, -25), RoadProfileLibrary.new(false).get_profile(kind), false, 0.0)
		var blocked := str(RoadClearance.plan_problem(plan, network)) if plan["ok"] else str(plan["reason"])
		var done := bool(plan["ok"]) and blocked.is_empty() and CommandStack.commit(RoadCommand.new(network, plan))
		check(done, "a %s across two paths %s" % [kind, blocked])
		await calm()
		await audit("%s across" % kind)
		await photo("cross_%s" % kind, Vector3(x + 9, 2.2, -39), Vector3(x + 1.5, 0.0, -48))
		await photo("cross_%s_high" % kind, Vector3(x + 22, 24, -26), Vector3(x + 1.5, 0.0, -52))
		if done:
			var here := world()
			CommandStack.undo()
			CommandStack.redo()
			await calm()
			compare(here, world(), "%s across, undone and redone" % kind)
	# The street goes, the paths stay whole.
	for s in network.get_segments():
		if s.profile != null and not s.profile.is_path() and s.sample_point(s.get_length() * 0.5).z < 0 and absf(s.sample_point(s.get_length() * 0.5).x) < 14:
			check(CommandStack.commit(RemoveRoadCommand.new(network, s.id)), "street piece %s removed" % s.id)
			await calm()
	await audit("street removed")
	await photo("street_gone", Vector3(12, 14, -30), Vector3(-6, 0.0, -52))
	var left := network.get_segments().filter(func(s: RoadSegment) -> bool: return s.profile.is_surfaced() and s.lot_id.is_empty())
	print("INFO public path pieces left after the street went: ", left.size())
	while CommandStack.get_undo_count() > count:
		if not CommandStack.undo():
			fault("undo: " + _last_notice)
			break
	await calm()
	compare(before, world(), "streets and paths undone")


func _terrain() -> void:
	var before := world()
	var count := CommandStack.get_undo_count()
	for i in 7:
		await lay("under the brushes: %s" % PathSurfaces.IDS[i], [Vector2(-40, -75 + i * 6), Vector2(0, -73 + i * 6), Vector2(40, -75 + i * 6)], PathSurfaces.IDS[i], {"curved": true})
	for mode: String in ["Raise", "Lower", "Flatten", "River", "Lake", "Woodland", "Wildflowers", "Evergreens"]:
		var x: float = {"Raise": -30, "Lower": -15, "Flatten": 0, "River": 15, "Lake": 30, "Woodland": -35, "Wildflowers": -5, "Evergreens": 25}[mode]
		var done := stroke(mode, Vector2(x, -78), Vector2(x, -32))
		await calm()
		print("INFO brush %s over the paths: %s" % [mode, done])
		await audit("%s over paths" % mode)
	await settle()
	var on_paving := 0
	var seen := 0
	for key: Vector2i in cover._tiles:
		var tile := cover.get_tile_plants(key)
		for kind: StringName in tile:
			var data := tile[kind] as PackedFloat32Array
			for i in range(0, data.size(), 16):
				var q := Vector2(data[i + 3], data[i + 11])
				seen += 1
				for row in root.ribbons.get_ribbons(Rect2(q, Vector2.ZERO).grow(0.01)):
					if row["surface"] in [&"stepping", &"boardwalk"]:
						continue
					var near := PathShape.nearest(row["points"], q)
					if near["distance"] < row["half_widths"][near["index"]] - 0.1:
						on_paving += 1
	check(on_paving == 0, "%d plants, %d on a path" % [seen, on_paving])
	await photo("land", Vector3(0, 32, -20), Vector3(0, 0, -58))
	await photo("land_eye", Vector3(-24, 1.7, -40), Vector3(-34, 0, -58))
	await photo("land_lake", Vector3(20, 2.0, -40), Vector3(32, 0, -58))
	while CommandStack.get_undo_count() > count:
		CommandStack.undo()
	await calm()
	compare(before, world(), "terrain and paths undone")
	# The way to (0, -190) may or may not be wet in this district: the ground decides.
	var lowest := INF
	for i in 1501:
		lowest = minf(lowest, TerrainService.get_height_at(0, -40 - i * 0.1))
	var r: Dictionary = await lay("to the edge", [Vector2(0, -40), Vector2(0, -190)], &"brick")
	check(r["built"] == (lowest >= PathRules.WATER_LEVEL_M), "to the edge: lowest ground %.2f m, built %s" % [lowest, r["built"]])


func _drafts() -> void:
	# A community draft over standing paths, then it is built.
	await lay("path where a community will be", [Vector2(-60, -80), Vector2(0, -60), Vector2(60, -40)], &"concrete", {"curved": true})
	await lay("dirt where a community will be", [Vector2(-60, -40), Vector2(60, -80)], &"dirt")
	var before := world()
	var count := CommandStack.get_undo_count()
	await add_community(Rect2(-80, -90, 160, 60), Vector2(20, 24))
	await calm()
	print("INFO community over paths: steps ", CommandStack.get_undo_count() - count, " lots ", lots().size())
	await audit("community over paths")
	await photo("community_on_paths", Vector3(0, 60, -5), Vector3(0, 0, -60))
	var crossed := 0
	for s in network.get_segments():
		if not s.profile.is_surfaced() or not s.lot_id.is_empty():
			continue
		for lot in parcels.get_parcels():
			for q in s.control_points:
				if Geometry2D.is_point_in_polygon(Vector2(q.x, q.z), lot.get_polygon()):
					crossed += 1
					break
	print("INFO public path pieces that lie on somebody's new lot: ", crossed)
	while CommandStack.get_undo_count() > count:
		if not CommandStack.undo():
			fault("undo community: " + _last_notice)
			break
	await calm()
	compare(before, world(), "community over paths undone")
