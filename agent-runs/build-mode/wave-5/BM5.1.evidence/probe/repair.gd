extends "res://agent-runs/build-mode/wave-5/BM5.5.evidence/probe/meet2.gd"
## The five faults of the wave gate, seen after the repair: `repair.gd`.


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
	camera.make_current()
	# 5 and 1: cut on a slope, drawn from sidewalk to sidewalk and on.
	_slope(0.03)
	await frames(40)
	await street(Vector2(40, -85), Vector2(44, -25))
	var half := network.get_segments()[-1].get_total_width() * 0.5
	for row: Array in [["brick", -60.0, half - 0.5], ["gravel", -48.0, half + 9.0]]:
		await lay("%s from sidewalk" % row[0], [Vector2(42 - half + 0.6, row[1]), Vector2(42 + row[2], row[1] + 1.0)], StringName(row[0]))
	await calm()
	for s in network.get_segments():
		var p := s.control_points[-1]
		if not s.profile.is_path() and p.z > -62 and p.z < -40:
			await photo("cut_%d" % int(-p.z), Vector3(p.x + 1, 3.0, p.z + 6), Vector3(p.x, 0, p.z))
			await photo("cut_%d_top" % int(-p.z), Vector3(p.x + 0.01, 14.0, p.z + 0.2), Vector3(p.x, 0, p.z))
	await photo("crossed", Vector3(60, 14, -30), Vector3(44, 0, -48))
	# 2: a boardwalk made weaker under a brick path.
	await lay("deck", [Vector2(-40, -50), Vector2(-10, -50)], &"boardwalk")
	await lay("brick over it", [Vector2(-25, -62), Vector2(-25, -38)], &"brick")
	await photo("deck_before", Vector3(-19, 2.4, -42), Vector3(-25, 0, -50))
	for s in network.get_segments():
		if s.profile.surface == &"boardwalk":
			check(CommandStack.commit(RoadCommand.new(network, PathPlan.replace(network, s.path_id, &"gravel", &""))), "replaced")
			break
	await calm()
	await photo("deck_replaced", Vector3(-19, 2.4, -42), Vector3(-25, 0, -50))
	await audit("all of it")
	# 4: the gate's meet2.gd water undoes to a fixed count that held while dirt went through
	# the lake. The same steps, undone to where they began.
	while CommandStack.get_undo_count() > 0:
		CommandStack.undo()
	await calm()
	stroke("Lake", Vector2(20, -50), Vector2(26, -45))
	await calm()
	for id in PathSurfaces.IDS:
		var r: Dictionary = await lay("%s through the lake" % id, [Vector2(-10, -48), Vector2(50, -48)], id)
		check(not r["built"], "%s: no path through water" % id)
	var before := world()
	var mark := CommandStack.get_undo_count()
	await lay("concrete beside the lake", [Vector2(-10, -80), Vector2(50, -80)], &"concrete")
	await lay("brick, then a river", [Vector2(-60, -40), Vector2(-10, -44)], &"brick")
	stroke("River", Vector2(-35, -70), Vector2(-35, -10))
	await calm()
	await audit("river under a path")
	while CommandStack.get_undo_count() > mark:
		CommandStack.undo()
	await calm()
	compare(before, world(), "river and paths undone to where they began")
	await _moved_house()
	print("RESULT repair: %d faults" % faults)


## 3: a house, garage and shed over a garden path, then moved to another lot.
func _moved_house() -> void:
	await add_community(Rect2(-90, 40, 180, 130), Vector2(26, 34))
	await calm()
	var free := big_lots()
	var c := free[0].get_centroid()
	var gate: Vector2 = network.nearest_street(c, 80.0)["point"]
	var way := (c - gate).normalized()
	await lay("garden path", [c + way * 10, gate], &"brick")
	var piece: RoadSegment = network.get_segments().filter(func(s: RoadSegment) -> bool: return s.is_private())[0]
	var request := estate(free[0])
	accept(request)
	check(CommandStack.commit(BuildingProperty.command(request)), "a house over the path")
	await calm()
	var home := lane.registry.get_instance(parcels.get_buildings_for(free[0].id)[0])
	var eye := c - way * 16 + way.orthogonal() * 16
	var length := func() -> float:
		return root.ribbons.rows_of(piece.id).reduce(func(sum: float, row: Dictionary) -> float: return sum + PathShape.lengths(row["points"])[-1], 0.0)
	var covered: float = length.call()
	await photo("house_there", Vector3(eye.x, 18, eye.y), Vector3(c.x, 0, c.y))
	var spot := free[1].get_centroid()
	var move := {"kind": &"relocate", "building_id": home.id, "transform": Transform3D(home.transform.basis, ground(spot.x, spot.y)), "parcel_id": free[1].id, "registry": lane.registry, "terrain": TerrainService}
	accept(move)
	check(CommandStack.commit(BuildingProperty.command(move)), "moved to the next lot")
	var at_once: float = length.call()
	await calm()
	await photo("house_gone", Vector3(eye.x, 18, eye.y), Vector3(c.x, 0, c.y))
	print("INFO path drawn: %.1f m with the house, %.1f m after the move" % [covered, at_once])
	check(at_once > covered + 5.0 and root.ribbons.rows_of(piece.id).size() == 1, "the path is whole again")
	await audit("house moved away")
