extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/speed.gd"
## profile.gd: what one preview of a held drag is made of, stage by stage (medians of 21).

const GroundPlanX := preload("res://systems/building_editor/build_mode/bm4_3_b/GroundPlan.gd")


func med(what: Callable, count: int = 21) -> float:
	var times: Array[float] = []
	for i in count:
		var t := Time.get_ticks_usec()
		what.call(i)
		times.append((Time.get_ticks_usec() - t) / 1000.0)
	return pct(times, 0.5)


func stages(tag: String, make: Callable) -> void:
	var trials: Array[BlockPlan] = []
	var out := {}
	out["trial"] = med(func(i: int) -> void: trials.append(make.call(i)))
	for t in trials:
		if t == null:
			print("INFO null trial in ", tag)
			return
	out["solve"] = med(func(i: int) -> void: trials[i].platforms())
	out["duplicate_plan"] = med(func(_i: int) -> void: session.plan.duplicate_plan())
	out["_trial"] = med(func(_i: int) -> void: session._trial())
	out["rebuild_cells"] = med(func(i: int) -> void: trials[i].rebuild_cells())
	for t in trials:
		t.platforms()
	var sinks := []
	out["append"] = med(func(i: int) -> void:
		var s := BlockMeshBuilder.GroundSink.new()
		BlockMeshBuilder.append(trials[i], s, Vector2.ZERO)
		sinks.append(s))
	var meshes := []
	out["commit"] = med(func(i: int) -> void: meshes.append(sinks[i].commit(BuildingMaterials.all())))
	var bare := trials[0].duplicate_plan()
	bare.attachments = []
	bare.rebuild_cells()
	out["append_no_platforms"] = med(func(_i: int) -> void:
		var s := BlockMeshBuilder.GroundSink.new()
		BlockMeshBuilder.append(bare, s, Vector2.ZERO))
	out["platform_mesh"] = med(func(i: int) -> void:
		var s := BlockMeshBuilder.GroundSink.new()
		BlockMeshBuilder.Platforms.append(trials[i], s, Vector2.ZERO))
	out["dress"] = med(func(i: int) -> void: builder._dress(builder._model, trials[i]))
	out["outlines"] = med(func(i: int) -> void: GroundPlanX.outlines(trials[i], [] as Array[PackedVector2Array]))
	out["living"] = med(func(i: int) -> void: builder._living.lay(&"open", GroundPlanX.outlines(trials[i], [] as Array[PackedVector2Array]), builder._content.global_transform))
	out["walk"] = med(func(i: int) -> void: GroundPlanX.walk(trials[i], builder._lot))
	out["earth"] = med(func(i: int) -> void: builder._earth.show(trials[i].grade))
	var made := []
	out["compile"] = med(func(i: int) -> void: made.append(trials[i].compile(&"draft")))
	out["cost"] = med(func(i: int) -> void: made[i].calculate_base_cost())
	out["show_trial"] = med(func(i: int) -> void: builder._show_trial(trials[i]))
	out["publish"] = med(func(_i: int) -> void: builder._publish_gesture())
	out["overlays"] = med(func(_i: int) -> void: builder._draw_overlays())
	out["pick_at"] = med(func(_i: int) -> void: builder._pick_at(Vector2(800, 450)))
	out["snapshot"] = med(func(_i: int) -> void: session.get_snapshot())
	out["emit"] = med(func(_i: int) -> void: session._emit_plan())
	out["tris"] = sinks[0].triangle_count()
	out["surfaces"] = sinks[0].materials_used().size()
	builder._show_trial(null)
	var text := ""
	for k: String in out:
		text += "%s %.2f | " % [k, out[k]]
	print("RESULT %s: %s" % [tag, text])
	await frames(10)


func open_home(plan: BlockPlan, spots: Array) -> void:
	var lot: ZoneParcel = spots.pop_front()
	home_id = build_on(lot, plan).id
	open(lot.id)
	await frames(60)
	session.select_mass(1)
	await view(0.6, 0.42, 32.0, Vector3(6, 2, 4))


func run() -> void:
	percent = 100
	await start_sandbox(true)
	quiet_window()
	await add_community(Rect2(-120, 40, 240, 140), Vector2(36, 44))
	if arg(1) == "slope":
		slope(0.06, lots()[0])
		await frames(30)
	var spots := lots()
	var raise := func(i: int) -> BlockPlan: return session.trial_mass(1, {"floors": 2 + i % 3})
	var wide := func(i: int) -> BlockPlan: return session.trial_mass(1, {"w": 10.0 + i * 0.5})
	await open_home(styled([[Rect2(0, 0, 12, 8), 0, 2, {}]]), spots)
	await stages("2 floors, raise", raise)
	await stages("2 floors, widen", wide)
	session.request_action(&"set_detail_rules", {"on": true})
	await frames(20)
	await stages("2 floors + details, raise", raise)
	await leave()
	await open_home(styled([[Rect2(0, 0, 12, 8), 0, 6, {}]]), spots)
	await stages("6 floors, widen", wide)
	await leave()
	for which: StringName in [&"porch_covered", &"porch_wrap"]:
		await open_home(with_porch(styled([[Rect2(0, 0, 12, 8), 0, 2, {}]]), [[which, 2.0]]), spots)
		var id := int(session.plan.attachments[0]["id"])
		session.select_attachment(id)
		await frames(5)
		var grip := {}
		for handle: Dictionary in builder._handles:
			if handle.get("edit") == "depth":
				grip = handle
		print("INFO grip ", grip)
		await stages(which, func(i: int) -> BlockPlan: return session.trial_platform({"id": id, "edit": grip.get("edit"), "step": 0.25, "metres": 0.05 * i}))
		await leave()
	await open_home(apartment(), spots)
	await stages("apartment 6 floors with balconies, widen", func(i: int) -> BlockPlan: return session.trial_mass(1, {"w": 20.0 + i * 0.5}))
	await leave()
	await open_home(complex_property(), spots)
	await stages("complex property, raise", func(i: int) -> BlockPlan: return session.trial_mass(1, {"floors": 2 + i % 3}))
