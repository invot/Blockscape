extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## A house with a planted garden gets a garage by the builder's button, then a gravel drive to it; both
## undone: garden, money and buildings as before.


func garden() -> int:
	for node in main.find_children("*", "Node3D", true, false):
		if node.get_script() != null and str(node.get_script().resource_path).ends_with("LotGardens.gd"):
			var count := 0
			for batch: Dictionary in node._placed.values():
				for shown: Node in batch.nodes:
					if shown is MultiMeshInstance3D and shown.visibility_range_begin <= 0.0:
						count += shown.multimesh.instance_count
			return count
	return -1


func run() -> void:
	percent = 100
	await start_sandbox(false)
	EconomyManager.set_balance_cents(900_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(30, 40))
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 9, 7), 0, 2, {}]], &"cottage")).id
	await frames(120)
	var plants := garden()
	var cents := funds()
	var count := lane.registry.get_count()
	var steps := CommandStack.get_undo_count()
	open(lot.id)
	await frames(90)
	await press_text("Add detached building")
	await frames(40)
	await shot("g_1_garage")
	await press(hud._primary, "Apply")
	await frames(60)
	if funds() == cents:
		await press(hud._primary, "Apply again (warnings)")
		await frames(60)
	await leave()
	check(lane.registry.get_count() == count + 1 and funds() < cents, "the garage stands (%d buildings)" % lane.registry.get_count())
	var garage: BuildingInstance = null
	for home in lane.registry.get_all():
		if home.parcel_id == lot.id and home.id != home_id:
			garage = home
	if garage == null:
		return
	var box: Rect2 = garage.get_aabb()
	var out := lot.frontage_dir.normalized()
	var from := box.get_center() + out * (absf(out.x) * box.size.x + absf(out.y) * box.size.y) * 0.5
	var to := from
	while Geometry2D.is_point_in_polygon(to, lot.polygon) and to.distance_to(from) < 40.0:
		to += out * 0.25
	var network := RoadService.get_network()
	var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([from + out * 0.2, to - out * 0.4]), "surface": &"gravel", "width": 2.6, "curved": false})
	check(plan["ok"] and CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, plan))), "a gravel drive of %.1f m %s" % [from.distance_to(to), plan.get("reason", "")])
	await frames(120)
	await far_look(home().transform.origin + Vector3(0, 1, 0), atan2(out.x, -out.y), 24.0, 13.0)
	await shot("g_2_drive")
	print("INFO garden %d plants before, %d now" % [plants, garden()])
	while CommandStack.get_undo_count() > steps:
		CommandStack.undo()
		await frames(10)
	await frames(200)
	await shot("g_3_undone")
	check(funds() == cents and lane.registry.get_count() == count and garden() == plants, "undone: %d of %d cents, %d of %d plants" % [funds(), cents, garden(), plants])
	print("RESULT garage faults %d" % faults)
