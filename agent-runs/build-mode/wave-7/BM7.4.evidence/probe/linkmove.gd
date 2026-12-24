extends "world.gd"
## A house with a porch, a deck and doors linked to paths, on a slope, moved to another lot and back
## with Ctrl+Z; money and district compared by BM6.5's book. Then looks at the porch. linkmove.gd <seed> <fall>

const Moved := preload("res://systems/building_editor/build_mode/bm3_1_b/BuildingProperty.gd")


func accepted(move: Dictionary) -> Dictionary:
	var offer := LiveLotQuote.compute(move)
	move["acknowledged"] = offer.get("issues", []).map(func(i: Dictionary) -> StringName: return StringName(str(i.get("code", ""))))
	move["acknowledged_revision"] = int(offer.get("issue_revision", -1))
	return LiveLotQuote.compute(move)


func run() -> void:
	rng.seed = int(arg(1, "5"))
	await setup(Rect2(-90, -90, 180, 170), Vector2(24, 36), 2_000_000_000)
	var free := lots()
	var lot: ZoneParcel = free[free.size() / 2]
	var fall := float(arg(2, "0.04"))
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var size := canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(size * size)
	for i in values.size():
		var at := canvas.pixel_to_world(i % size, i / size)
		values[i] = canvas.get_height_at(at.x, at.y) + 4.0 + clampf(lot.frontage_dir.dot(at - lot.get_centroid()) * fall, -4.0, 4.0)
	canvas.set_height_region(Rect2i(0, 0, size, size), values)
	canvas.flush_all()
	await frames(60)
	var plan := design("House", [[Rect2(0, 0, 11, 7), 0, 2, {"roof": "gable"}]])
	Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
	plan.rebuild_cells()
	var porch := put(plan, &"porch_covered", 0, 5.5, {"width_m": 6.0, "depth_m": 2.0})
	var deck := put(plan, &"deck_raised", 2, 5.5, {"width_m": 6.0, "depth_m": 3.0})
	var house := build_on(lot, plan)
	check(house != null, "porch and deck stand on the slope")
	await calm()
	var out := lot.frontage_dir
	var rings := shapes(house)
	for id: int in [porch, deck]:
		var ring: PackedVector2Array = rings[rings.keys().filter(func(k: String) -> bool: return int(k.get_slice(":", 0)) == id)[0]]
		var way := out if id == porch else -out
		var far := -INF
		for p in ring:
			far = maxf(far, p.dot(way))
		var middle := Vector2.ZERO
		for p in ring:
			middle += p / ring.size()
		var foot := middle + way * (far - middle.dot(way) + (0.1 if id == porch else 1.0))
		await tell(foot, way)
	var rows: Array = homes_links.get_links(house.id)
	print("INFO doors ", brief(rows))
	for row: Dictionary in rows:
		if int(row["id"]) < 0:
			check(homes_links.link_action(house.id, int(row["id"]), &"accept"), "offer taken")
	await calm()
	house = lane.registry.get_instance(house.id)
	print("INFO doors ", brief(homes_links.get_links(house.id)))
	for row: Dictionary in homes_links.get_links(house.id):
		if int(row["id"]) > 0:
			check(homes_links.link_action(house.id, int(row["id"]), &"lock"), "locked")
	await calm()
	house = lane.registry.get_instance(house.id)
	print("INFO locked ", brief(homes_links.get_links(house.id)))
	await eyes(house, porch, out)
	var was := house.blueprint.blocks.duplicate(true)
	var goal: ZoneParcel = null
	for other in lots():
		if other.id != lot.id and other.get_building_ids().is_empty() and other.frontage_dir.dot(out) > 0.9:
			goal = other
	await open_book()
	var target := goal.get_centroid()
	var move := {"kind": &"relocate", "building_id": house.id, "transform": Transform3D(house.transform.basis, ground(target.x, target.y)), "parcel_id": goal.id, "from_parcel_id": lot.id, "registry": lane.registry, "terrain": TerrainService}
	var offer := accepted(move)
	print("INFO move ", offer.get("can_apply"), " ", offer.get("charge_cents"), " ", offer.get("reason"))
	var command: EditorCommand = Moved.command(move)
	var price := -command.cost_cents
	check(CommandStack.commit(command), "moved %s" % _last_notice)
	await book("moved", price)
	house = lane.registry.get_instance(house.id)
	print("INFO doors after ", brief(homes_links.get_links(house.id)))
	var shown := BlockPlan.from_dict(house.blueprint.blocks)
	for id: int in [porch, deck]:
		check(shown.platform(id)["status"] == &"ok" and (shown.platform(id)["issues"] as Array).is_empty(), "platform %d fine there: %s" % [id, shown.platform(id)["issues"]])
	check(house.blueprint.blocks["attachments"] == was["attachments"], "same porch and deck")
	await travel(1)
	house = lane.registry.get_instance(house.id)
	print("RESULT linkmove faults %d" % _bad)


func tell(foot: Vector2, way: Vector2) -> void:
	var from := foot + way * 3.0
	if way.dot(parcels.parcel_at(foot).frontage_dir) > 0.0: # from the sidewalk
		from = foot
		while Geometry2D.is_point_in_polygon(from, parcels.parcel_at(foot).get_polygon()):
			from += way * 0.25
		from += way * 0.6
	var done := PathPlan.stroke(network, {"grips": PackedVector2Array([from, foot]), "width": 1.2, "curved": false, "surface": &"brick", "edge": &""})
	check(done["ok"] and CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, done))), "a path to the steps %s" % done.get("reason", ""))
	await calm()


## From the lawn in front, from the uphill side and from under the porch roof.
func eyes(house: BuildingInstance, porch: int, out: Vector2) -> void:
	var rings := shapes(house)
	var ring: PackedVector2Array = rings[rings.keys().filter(func(k: String) -> bool: return int(k.get_slice(":", 0)) == porch)[0]]
	var middle := Vector2.ZERO
	for p in ring:
		middle += p / ring.size()
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	camera.set_process(false)
	camera.set_physics_process(false)
	var floor_y := house.transform.origin.y
	var side := out.orthogonal()
	for one: Array in [["ceiling", middle + side * 2.4 - out * 0.3, 0.9, middle - side * 2.0, 2.6], ["front", middle + out * 6.0 + side * 4.0, 2.2, middle, 0.8], ["side", middle + side * 8.0 + out * 1.5, 1.8, middle, 0.6]]:
		camera.global_position = Vector3(one[1].x, floor_y + one[2], one[1].y)
		camera.look_at(Vector3(one[3].x, floor_y + one[4], one[3].y))
		await frames(25)
		await shot("k_%s" % one[0])
	camera.set_process(true)
	camera.set_physics_process(true)
