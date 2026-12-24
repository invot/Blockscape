extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## Items of a plain house and of one with a porch on falling ground, by their drawn vertices.
## hill.gd <fall> [porch]. Items at 0.14 m stand on the porch floor.


var made_at := Transform3D.IDENTITY


func gaps(when: String) -> void:
	await frames(30)
	var names := {}
	var Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
	for id: StringName in Decor.ids():
		names[Decor.mesh(id, 0)] = String(id)
	var said := []
	var worst := 0.0
	for shown: MultiMeshInstance3D in lane.registry._details.find_children("*", "MultiMeshInstance3D", true, false):
		if shown.visibility_range_begin > 0.0 or shown.is_queued_for_deletion():
			continue
		for i in shown.multimesh.instance_count:
			var at := shown.global_transform * shown.multimesh.get_instance_transform(i)
			var least := INF
			var most := -INF
			var low := INF
			var name: String = names.get(shown.multimesh.mesh, "")
			if name not in ["bench", "pot_round", "pot_cluster", "planter_box", "chair_bistro", "table_round"]:
				continue
			var points: PackedVector3Array = shown.multimesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for v in points:
				low = minf(low, v.y)
			for v in points:
				if v.y < low + 0.02:
					var p := at * v
					var gap := p.y - TerrainService.get_height_at(p.x, p.z)
					least = minf(least, gap)
					most = maxf(most, gap)
			if least > 0.45 or (least + most) * 0.5 > 0.3 or (arg(2) == "porch" and absf((made_at.affine_inverse() * at.origin).x) < 2.0 and (made_at.affine_inverse() * at.origin).z < -3.5):
				continue # on the porch or the doorstep
			worst = maxf(worst, absf(least + most) * 0.5)
			var local := made_at.affine_inverse() * at.origin
			said.append("%s %.2f..%.2f at (%.1f, %.1f)" % [name, least, most, local.x, local.z])
	print("INFO %s: %d on the lawn, the middle of the feet at most %.2f m off | %s" % [when, said.size(), worst, said])
	check(worst < 0.04 and said.size() > 2, when)


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(2_000_000_000)
	slope(float(arg(1, "0.08")), lots()[2])
	await frames(60)
	for porch: bool in [arg(2) == "porch"]:
		var one := BlockSession.new()
		one.plan = styled([[Rect2(0, 0, 9, 7), 0, 1, {}]], &"cottage")
		one.plan.set_detail_rules(DetailRules.rules(1.0))
		one.selected = 1
		if porch:
			one.request_action(&"add_attachment", {"preset": &"porch_covered"})
		for spot: Vector2 in [Vector2(-3, 3), Vector2(4, 11), Vector2(12, 4)]:
			one.request_action(&"add_detail", {"item": "bench", "host": AttachmentRules.ground_host(spot)})
		var made := build_on(lots()[2], one.plan)
		check(made != null, "built, porch %s" % porch)
		if made == null:
			continue
		made_at = made.transform
		await gaps("%s, porch %s" % [arg(1, "0.08"), porch])
		await far_look(made.transform.origin, lots()[2].frontage_dir.angle() - 0.6 if porch else lots()[2].frontage_dir.angle() + 0.6, 12.0, 4.0)
		await shot("hill_%s_%s" % [arg(1, "0.08"), porch])
	print("RESULT hill faults %d" % faults)
