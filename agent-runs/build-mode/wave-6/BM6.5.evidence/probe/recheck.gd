extends "links.gd"
## Are the fences drawn right when only the ones beside a change are looked at? recheck.gd <seed> <steps>
## Streets, houses, moves, paths, terrain and undo beside and across fences; after every step, undo
## and redo, each drawn fence is compared with one built from scratch over a fresh map of the district.

var looked := 0
var cut_now := 0
var most_cut := 0
var recut := 0
var _was := {}


func run() -> void:
	dice.seed = int(arg(1, "1"))
	await setup(Rect2(-90, 20, 180, 150), Vector2(26, 34), 900_000_000)
	if dice.randf() < 0.5:
		_slope(0.04)
	await frames(60)
	for i in 3:
		build_on(lots()[dice.randi() % lots().size()], house_plan())
	CommandStack.clear()
	await calm()
	history = [world()]
	var done := {}
	for i in int(arg(2, "60")):
		var kind := await step()
		done[kind.left(20)] = int(done.get(kind.left(20), 0)) + 1
		await full("step %d %s" % [i, kind.left(50)])
	print("INFO did ", done)
	while CommandStack.get_undo_count() > 0 and CommandStack.undo():
		await match_history("back")
	while CommandStack.get_redo_count() > 0 and CommandStack.redo():
		await match_history("forward")
	for round in 2:
		check(SaveService.save_slot(&"recheck") == OK and SaveService.load_slot(&"recheck") == OK, "saved and loaded")
		await frames(60)
		parts()
		network = RoadService.get_network()
		bind()
		await calm()
		await full("reload %d" % round)
	# and the check still works in the loaded district
	for i in 6:
		var kind := await step()
		await full("after the reload, %s" % kind.left(50))
	print("RESULT recheck seed %s: %d faults; %d fences compared, %d times the cuts of a fence changed, at most %d cut at once" % [arg(1), faults, looked, recut, most_cut])


func match_history(what: String) -> void:
	await super(what)
	await full("%s to %d" % [what, CommandStack.get_undo_count()])


func step() -> String:
	var all := fences.get_fences()
	if OS.has_environment("DEAF") and fences._map != null and fences._map.planting_changed.is_connected(fences._streets_or_houses_changed):
		fences._map.planting_changed.disconnect(fences._streets_or_houses_changed) # does this probe notice?
	var roll := dice.randf()
	if roll < 0.35 or all.size() < 4:
		# a fence over free lots, where houses and streets come later
		var free := lots()
		if free.is_empty():
			return "none"
		var c: Vector2 = free[dice.randi() % free.size()].get_centroid()
		var line := Transform2D(dice.randf() * TAU, c) * PackedVector2Array([Vector2(-10, -1), Vector2(0, 1), Vector2(9, -2)])
		if not fencer.refusal(line).is_empty():
			return "fence refused"
		return await commit("fence", fences.build_fence(FenceCatalog.IDS[dice.randi() % 5], dice.randf_range(0.6, 2.0), line))
	var record: Dictionary = all[dice.randi() % all.size()]
	var at := FenceShape.at(record["points"], dice.randf() * FenceShape.length(record["points"]))
	if roll < 0.5:
		var way := Vector2.from_angle(dice.randf() * TAU) * dice.randf_range(14, 30)
		var profile := RoadProfileLibrary.new(false).get_profile([&"street", &"alley", &"lane", &"walkway"][dice.randi() % 4])
		var plan := network.plan_placement(&"", ground(at.x - way.x, at.y - way.y), ground(at.x + way.x, at.y + way.y), profile, dice.randf() < 0.4, dice.randf_range(-6, 6))
		if not plan["ok"] or not RoadClearance.plan_problem(plan, network).is_empty():
			return "road refused"
		return await commit("road over a fence", LinkedEdit.wrap(RoadCommand.new(network, plan)))
	if roll < 0.62:
		var near: Array = lots()
		near.sort_custom(func(a: ZoneParcel, b: ZoneParcel) -> bool: return a.get_centroid().distance_to(at) < b.get_centroid().distance_to(at))
		if near.is_empty():
			return "none"
		var count := CommandStack.get_undo_count()
		if build_on(near[0], house_plan()) == null:
			return "house refused"
		await note("house at a fence", count)
		return "house at a fence"
	if roll < 0.72:
		var count := CommandStack.get_undo_count()
		if not stroke(["Raise", "Lower", "Smooth", "Flatten"][dice.randi() % 4], at - Vector2(6, 2), at + Vector2(6, 3)):
			return "land refused"
		await note("land at a fence", count)
		return "land at a fence"
	return await super()


func commit(what: String, command: EditorCommand) -> String:
	var count := CommandStack.get_undo_count()
	if not CommandStack.commit(command):
		return what + " refused late"
	await note(what, count)
	return what


func full(when: String) -> void:
	await calm()
	var map := ProtectionMap.new(TerrainService.get_canvas())
	map.update()
	var homes := lane.registry.get_all()
	cut_now = 0
	var seen := {}
	for record in fences.get_fences():
		var id: StringName = record["id"]
		var streets := map.paving_near(FenceShape.bounds(record["points"]).grow(4.0)).filter(func(row: Dictionary) -> bool: return row["kind"] != &"path")
		var rows: Array[Dictionary] = []
		rows.assign(streets)
		var blocked := func(p: Vector2) -> bool:
			return ProtectionMap.on_paving(rows, p) or homes.any(func(h: BuildingInstance) -> bool: return Geometry2D.is_point_in_polygon(p, h.get_footprint_world()))
		var facts := PackedByteArray()
		var stops := FenceShape.posts(record["points"])
		for i in range(1, stops.size()):
			facts.append(int(blocked.call(FenceShape.at(record["points"], (stops[i - 1] + stops[i]) * 0.5))))
		cut_now += int(facts.has(1))
		seen[id] = facts
		if _was.has(id) and _was[id] != facts:
			recut += 1
		looked += 1
		var live := fences.get_mesh(id) as ArrayMesh
		var anew := FenceMesh.build(record, FenceField.holes_of(record), blocked)
		if live == null or prints_of(live) != prints_of(anew):
			fault("%s: %s is drawn out of date, %d of %d sections cut, corners %s %s" % [when, id, facts.count(1), facts.size(), corners(live), corners(anew)])
			fences._dirty[id] = true # do not report the same one for ever
	if fences._nodes.size() != fences.get_fences().size():
		fault("%s: %d fences drawn, %d there" % [when, fences._nodes.size(), fences.get_fences().size()])
	_was = seen
	most_cut = maxi(most_cut, cut_now)


func prints_of(mesh: ArrayMesh) -> Array:
	var out := []
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var sum := PackedInt32Array()
		for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			sum.append_array([roundi(v.x * 500), roundi(v.y * 500), roundi(v.z * 500)])
		out.append(hash(sum))
	return out


func corners(mesh: ArrayMesh) -> int:
	var n := 0
	for i in (mesh.get_surface_count() if mesh != null else 0):
		n += (mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return n
