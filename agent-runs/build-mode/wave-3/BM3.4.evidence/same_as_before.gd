extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## One district without accessories: growth, households, metrics, a goal and a save
## round trip, printed as SAME lines. Run on two versions of the project and diff.


func same(what: String, value: Variant) -> void:
	print("SAME %s %s" % [what, var_to_str(value).sha256_text().left(20)])


func note(what: String, value: Variant) -> void:
	print("SAME %s = %s" % [what, value])


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(10_000_000_000)
	if arg(1) == "mixed":
		await add_use(Rect2(-190, -190, 180, 180), &"commercial")
		await add_use(Rect2(10, -190, 180, 180), &"office")
		await add_use(Rect2(-190, 10, 180, 180), &"industrial")
		await add_use(Rect2(10, 10, 180, 180), &"housing")
	else:
		await add_community(Rect2(-170, -170, 340, 340), Vector2(18, 28))
	note("lots", parcels.get_count())
	var growth: DistrictBuildingGrowth = main.get_node("%World").find_children("*", "DistrictBuildingGrowth", true, false)[0]
	for cycle in (30 if arg(1) == "mixed" else 12):
		var summary := growth.run_cycle(true)
		note("growth %d" % cycle, [lane.registry.get_count(), summary.get("reason_code", ""), summary.get("placed", summary.get("placed_count", ""))])
	report("after growth")
	var sections := {&"parcels": parcels.save_state().duplicate(true), &"buildings": lane.registry.save_state().duplicate(true)}
	note("load check", lane.registry.district_load_problem(sections))
	parcels.load_state(sections[&"parcels"])
	lane.registry.load_state(sections[&"buildings"])
	await frames(5)
	report("after reload")
	note("growth after reload", [growth.run_cycle(true).get("reason_code", ""), lane.registry.get_count()])


func report(when: String) -> void:
	note(when + ": buildings", lane.registry.get_count())
	var occupied := 0
	var uses := {}
	var types := {}
	for lot in parcels.get_parcels():
		occupied += int(not lot.building_ids.is_empty())
	for home in lane.registry.get_all():
		types[home.blueprint.name] = int(types.get(home.blueprint.name, 0)) + 1
		uses[home.blueprint.use_tag] = int(uses.get(home.blueprint.use_tag, 0)) + 1
	note(when + ": occupied lots", occupied)
	note(when + ": uses", uses)
	note(when + ": designs", types)
	same(when + ": lot section", parcels.save_state())
	same(when + ": building section", lane.registry.save_state())
	var sim: Object = ServiceLocator.get_service(&"sim")
	sim.call("refresh_parcels")
	for i in 3:
		note(when + ": moved in", sim.call("run_demand_pass"))
	note(when + ": households, agents, capacity", [sim.call("get_household_count"), sim.call("get_agent_count"), sim.call("get_capacity")])
	var people: Array = []
	for i in parcels.get_count():
		people.append(sim.call("get_parcel_population", i))
	same(when + ": people per lot", people)
	var metrics: MetricsService = ServiceLocator.get_service(&"metrics")
	metrics.call("_mark_full")
	metrics.recompute_dirty()
	for id: Variant in MetricConfig.METRIC_IDS:
		same(when + ": field " + str(id), metrics.get_field(StringName(id)))
	var goal := ScenarioObjective.new()
	goal.zone = -1
	var scenarios := ScenarioService.new()
	for use: StringName in [&"residential", &"commercial", &"civic", &"industrial"]:
		goal.use_tag = use
		note(when + ": goal " + use, scenarios.call("_count_buildings", goal))
	scenarios.free()
	# Money: two hours, line by line, then what the treasury got.
	var economy: EconomyService = main.find_children("*", "EconomyService", true, false)[0]
	for hour in 2:
		var had := EconomyManager.get_balance_cents()
		economy.accrue_hour(10 + hour, 1, 1, 1)
		note(when + ": treasury change", EconomyManager.get_balance_cents() - had)
	note(when + ": revenue", economy.get_current_report().get("revenue_lines"))
	note(when + ": expense", economy.get_current_report().get("expense_lines"))
	same(when + ": economy snapshot", economy.build_snapshot())
	same(when + ": economy section", economy.save_state())
	var badges := UtilityStatusMarkers.new()
	add_child(badges)
	# A network without a single line: every property is unserved.
	var before: Object = ServiceLocator.get_service(&"utilities")
	var bare := UtilityService.new()
	add_child(bare)
	badges.set_service(bare)
	badges.refresh_now()
	note(when + ": badges", badges.get_marked_ids().size())
	same(when + ": badge places", [badges.get_marked_ids(), badges.get_marker_transforms()])
	badges.free()
	bare.free()
	if before != null:
		ServiceLocator.register(&"utilities", before)


## A second community beside the first, of one land use.
func add_use(area: Rect2, use: StringName) -> void:
	var session: Object = ServiceLocator.get_service(&"community_planner")
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await frames(3)
	var plan := CommunityPlan.new()
	var c := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
	for i in 4:
		var edge := CommunityEdge.new()
		edge.start = c[i]
		edge.end = c[(i + 1) % 4]
		plan.edges.append(edge)
	plan.params.land_use = use
	plan.sanitise()
	var snap := plan.to_snapshot()
	snap["entries"] = [{"id": "entry_1", "edge_index": 2 if area.position.y > 0 else 0, "t_along_edge": 0.5, "mode": 0}]
	if not session.is_active():
		session.set_active(true)
	session.request_planner_action(&"load_plan", {"plan": snap})
	session.request_planner_action(&"select_step", {"step": &"streets"})
	session.request_planner_action(&"select_pattern", {"pattern": &"grid"})
	for pair: Array in [["lot_width_m", 30.0], ["lot_depth_m", 36.0], ["block_length_m", 120.0], ["seed", 7]]:
		session.request_planner_action(&"set_param", {"key": StringName(pair[0]), "value": pair[1]})
	session.evaluate_preview_now()
	session.request_planner_action(&"select_step", {"step": &"review"})
	session.request_planner_action(&"commit", {})
	session.request_planner_action(&"confirm_commit", session.get_commit_confirm())
	await frames(20)
	note("community %s" % use, [parcels.get_count(), session.get_last_commit_refusal()])
	if session.is_active():
		session.set_active(false)
	ToolService.deactivate()
	await frames(5)
