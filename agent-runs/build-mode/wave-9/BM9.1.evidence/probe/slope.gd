extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## Items in the garden of a house on falling ground: how far from the lawn do they stand?


func gaps(when: String) -> void:
	await frames(5)
	var worst := 0.0
	var count := 0
	var raised := 0
	for shown: MultiMeshInstance3D in lane.registry._details.find_children("*", "MultiMeshInstance3D", true, false):
		if shown.visibility_range_begin > 0.0 or shown.multimesh.mesh not in [BlockSession.Details.Catalog.Decor.mesh(&"bench"), BlockSession.Details.Catalog.Decor.mesh(&"pot_round")]:
			continue
		for i in shown.multimesh.instance_count:
			var foot := shown.global_transform * shown.multimesh.get_instance_transform(i).origin
			if not on_lawn(foot):
				raised += 1
				continue
			var gap := foot.y - TerrainService.get_height_at(foot.x, foot.z)
			count += 1
			worst = gap if absf(gap) > absf(worst) else worst
	print("RESULT %s | %d items on the ground, the worst %.2f m from the lawn; %d on a porch" % [when, count, worst, raised])


## Whether what is drawn here is meant to stand on the lawn, not on a porch.
func on_lawn(foot: Vector3) -> bool:
	for house: BuildingInstance in lane.registry._instances.values():
		var at := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd").place(house.transform, house.blueprint.footprint_centroid())
		var here := at.affine_inverse() * foot
		for entry: Dictionary in ServiceLocator.get_service(&"building_details").get_details(house.id):
			for part: Transform3D in entry["parts"]:
				if Vector2(part.origin.x - here.x, part.origin.z - here.z).length() < 0.05:
					return entry["lawn"]
	push_error("nothing in the plan stands at %s" % foot)
	return true


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(2_000_000_000)
	var lot := lots()[2]
	slope(float(arg(1, "0.08")), lot)
	await frames(60)
	for porch: bool in ([false] if arg(2) == "plain" else [false, true]):
		var one := BlockSession.new()
		one.plan = styled([[Rect2(0, 0, 9, 7), 0, 1, {}]], &"cottage")
		one.plan.set_detail_rules(DetailRules.rules(1.0))
		one.selected = 1
		if porch:
			one.request_action(&"add_attachment", {"preset": &"porch_covered"})
		for spot: Vector2 in [Vector2(1, -2), Vector2(8, -3.5), Vector2(-4, 3), Vector2(4, 11)]:
			one.request_action(&"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(spot)})
		var made := build_on(lot if not porch else lots()[4], one.plan)
		if made == null:
			continue
		home_id = made.id if not porch else home_id
		await frames(30)
		await gaps("with a porch" if porch else "plain")
		await far_look(home().transform.origin, PI * 0.0 + lot.frontage_dir.angle() + 0.6, 17.0, 6.0)
		await shot("slope_%s" % porch)
	slope(-0.05, lot)
	await frames(10)
	await gaps("after the ground was changed")
	check(SaveService.save_slot(&"s") == OK and SaveService.load_slot(&"s") == OK, "loaded")
	await frames(60)
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	await gaps("after loading")
	open(lot.id)
	await frames(60)
	await view(0.5, 0.35, 20.0, Vector3(4, 0.5, -1))
	for entry in session.plan.details():
		if entry["item"] == "bench":
			var box: AABB = BlockBuilder.DetailView.boxes(entry, builder._lawn(builder._model, session.plan))[0]
			var at := at_plan(box.get_center())
			if builder.get_global_rect().has_point(at):
				await click(at)
				print("RESULT click on bench %s picks %s" % [entry["id"], session.selected_detail])
	await shot("slope_builder")
