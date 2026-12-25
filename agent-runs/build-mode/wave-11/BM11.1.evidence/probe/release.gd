extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/scenes.gd"
## Scene 2b: Wave 0's suburban lot measured in exactly the same way, with what Waves 5 to 9 added:
## porch and deck, ivy and clematis, details, a brick and a gravel path, a fence round the garden with
## roses on it. release.gd suburban


func suburban() -> BlockPlan:
	var session := BlockSession.new()
	session.plan = super()
	session.select_mass(int(session.plan.masses[0]["id"]))
	for preset: StringName in [&"porch_covered", &"deck_raised"]:
		check(session.request_action(&"add_attachment", {"preset": preset}), "added %s" % preset)
	var plan := session.plan
	var part: Dictionary = plan.masses[0]
	for n in 2:
		plan.climbers.append(ClimberRules.make(900 + n, ["ivy", "clematis"][n], ClimberRules.wall_host(int(part["id"]), n * 2, float(part["w"]), 0.7 if n == 0 else 1.4), 7 + n))
	plan.set_detail_rules(DetailRules.rules())
	plan.rebuild_cells()
	return plan


func paint_cover(area: Rect2, mix: int) -> void:
	await super(area, mix)
	var home: BuildingInstance = lane.registry.get_all()[0]
	var lot := parcels.get_parcel(home.parcel_id)
	var mid := lot.get_centroid()
	var out := lot.frontage_dir.normalized()
	var side := Vector2(-out.y, out.x)
	var network := RoadService.get_network()
	for row: Array in [[mid + out * 14.0 + side * 7.7, mid - out * 2.0 + side * 7.7, &"brick"], [mid - out * 11.0 + side * 6.5, mid - out * 11.0 - side * 6.5, &"gravel"]]:
		var plan := PathPlan.stroke(network, {"grips": PackedVector2Array([row[0], row[1]]), "surface": row[2], "width": 1.4, "curved": false})
		check(plan["ok"] and CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(network, plan))), "%s path %s" % [row[2], plan.get("reason", "")])
	var fences: FenceField = ServiceLocator.get_service(&"fences")
	var store: ClimberStore = ServiceLocator.get_service(&"climbers")
	var line := PackedVector2Array([mid - side * 8.4 + out * 2.0, mid - side * 8.4 - out * 13.2, mid + side * 8.4 - out * 13.2, mid + side * 8.4 + out * 2.0])
	check(CommandStack.commit(fences.build_fence(&"picket", 1.0, line)), "a garden fence")
	for at in [3.0, 10.0, 22.0]:
		var walls := store.surfaces_near(Rect2(mid - Vector2(20, 20), Vector2(40, 40)))
		var command := store.plant("rose", ClimberRules.host_on(walls[0], at))
		check(command != null and CommandStack.commit(command), "a rose at %.0f m" % at)
	await frames(240)
