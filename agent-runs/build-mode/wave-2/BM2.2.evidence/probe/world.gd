extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM2.2 in the real window: every family drawn by dragging, built, seen from the
## district camera, reopened and changed. Synthetic input through the root window.


func run() -> void:
	if arg(1) == "creator":
		await start_sandbox(false)
		EconomyManager.is_infinite_funds = true
		await add_community(Rect2(-120, 40, 240, 140), Vector2(45, 50))
		await _creator()
		return
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = true
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	if arg(1) == "surface":
		await _surface()
		return
	if arg(1) == "drag":
		var held: BlockBuilder = lane.open_builder(null, lots()[0].id)
		await frames(12)
		for id: StringName in [&"cottage", &"victorian", &"urban"]:
			for floors in [2, 6]:
				held.session.request_action(&"set_family", {"value": id, "scope": &"building"})
				held.session.set_mass(1, {"w": 9.0, "d": 8.0, "floors": floors})
				held.frame_building()
				await frames(20)
				await time_drag("%s %d floors" % [id, floors], held, 60)
		held.close()
		return
	var free := lots()
	var ids := BlockSession.Styles.ids()
	print("INFO lots ", free.size())
	var worst := 0.0
	for i in ids.size():
		var builder: BlockBuilder = lane.open_builder(null, free[i].id)
		await frames(12)
		var session := builder.session
		session.request_action(&"set_family", {"value": ids[i], "scope": &"building"})
		await frames(6)
		var from := handle_at(builder, 4)
		move_to(from)
		await frames(2)
		button(from, MOUSE_BUTTON_LEFT, true)
		var way := Vector2(0, [-4, -14, -30][i % 3])
		for step in range(1, 9):
			move_to(from + way * step / 8.0, 1, way / 8.0)
			await frames(1)
		if i < 2:
			await shot("w_drag_%s" % ids[i])
		button(from + way, MOUSE_BUTTON_LEFT, false)
		await frames(6)
		var start := Time.get_ticks_usec()
		var preview := BlockMeshBuilder.build(session.plan, session.blueprint().footprint_centroid())
		worst = maxf(worst, (Time.get_ticks_usec() - start) / 1000.0)
		if i in [1, 4, 7]:
			await shot("w_built_%s" % ids[i])
		var before := lane.registry.get_all().size()
		await key(KEY_ENTER)
		if builder.is_open():
			await key(KEY_ENTER)
		await frames(6)
		check(not builder.is_open() and lane.registry.get_all().size() == before + 1, "%s is built (%s)" % [ids[i], session.site_status.get("text", "")])
		if lane.registry.get_all().size() == before + 1:
			var standing: BuildingInstance = lane.registry.get_all()[-1]
			check(_points(BuildingShellBuilder.build_mesh(standing.blueprint)) == _points(preview), "%s stands as it was previewed" % ids[i])
		elif builder.is_open():
			builder.close()
	print("INFO slowest full mesh %.1f ms" % worst)
	await frames(30)
	for view: Array in [["w_district", 35.0, 60.0], ["w_street", 18.0, 26.0]]:
		var step := rts_path(Vector3(-10, 0, 150), view[1], view[2], 0.0)
		step.call(0.5)
		await frames(20)
		await shot(view[0])
	var last: BuildingInstance = lane.registry.get_all()[2]
	EventBus.action_requested.emit(&"edit_shell", last)
	await frames(20)
	var editor: BlockBuilder = lane.get_builder()
	check(editor.session.get_snapshot()["at_baseline"], "a standing building opens unchanged")
	editor.session.request_action(&"shuffle", {"scope": &"building"})
	await frames(6)
	await key(KEY_ENTER)
	if editor.is_open():
		await key(KEY_ENTER)
	await frames(6)
	check(not editor.is_open(), "a shuffled look is applied")


## Real clicks on the resize dots of a small house, opening camera, BM2.4's panel.
func _surface() -> void:
	var builder: BlockBuilder = lane.open_builder(null, lots()[0].id)
	await frames(40)
	var session := builder.session
	check(await press_button("Surface"), "the panel's Surface button")
	await frames(4)
	check(session.scope == &"surface", "surface scope")
	var hits := 0
	for dir in 4:
		var at := handle_at(builder, dir)
		var hit: bool = not builder._handle_at(at - builder.global_position).is_empty()
		session.surface = {}
		await click(at)
		await frames(3)
		if hit and not session.surface.is_empty():
			hits += 1
			print("INFO dot %d picks %s" % [dir, session.get_snapshot()["surface"]["label"]])
	check(hits >= 2, "%d of 4 dots pick what is behind them" % hits)
	check(session._undo.is_empty(), "and no click changed the building")
	await shot("w_surface")
	builder.close()


func _creator() -> void:
	for id: StringName in BlockTemplates.CREATOR:
		var made := _place(BlueprintLibrary.load_blueprint(id))
		if made == null:
			print("INFO %s found no lot" % id)
			continue
		EventBus.action_requested.emit(&"edit_shell", made)
		await frames(20)
		if id == &"stock_corner_storefront":
			lane.get_builder().session.request_action(&"advanced")
			await frames(10)
			print("INFO fine-tune opened; standing record kept: ", made.blueprint.has_authoring())
			var studio: Control = lane.get("_studio")
			if studio != null and studio.has_method("get_blueprint") and studio.visible and studio.call("get_blueprint") != null:
				check((studio.call("get_blueprint") as BuildingBlueprint).has_authoring(), "Fine-tune opens the detailed record")
				studio.call("close")
			EventBus.action_requested.emit(&"edit_shell", made)
			await frames(20)
		var kind := BlueprintLibrary.shell_kind(made.blueprint)
		var editor: BlockBuilder = lane.get_builder()
		var part := editor.session.selected_mass()
		editor.session.set_mass(int(part["id"]), {"floors": int(part["floors"]) + 1})
		await frames(4)
		if id == &"stock_terrace_porch":
			await shot("w_creator_porch")
		await key(KEY_ENTER)
		if editor.is_open():
			await key(KEY_ENTER)
		await frames(6)
		check(kind == &"blocks" and not editor.is_open(), "%s is reshaped and applied (%s)" % [id, editor.session.site_status.get("text", "")])
		if editor.is_open():
			editor.close()
		await key(KEY_Z, true)
		check(made.blueprint.has_authoring(), "%s: undo gives the detailed record back" % id)


## The way the Build tool places a design from the shelf: the shell itself.
func _place(shell: BuildingBlueprint) -> BuildingInstance:
	for lot in lots():
		var site := BlockLotSite.for_lot(shell, lot.id, lane.registry)
		if site.is_empty():
			continue
		var at: Transform3D = site["transform"]
		var request := {"blueprint": shell, "registry": lane.registry, "terrain": TerrainService, "kind": LiveLotQuote.KIND_NEW,
			"parcel_id": lot.id, "anchor": Vector2(at.origin.x, at.origin.z), "rotation": at.basis.get_euler().y, "snap": false}
		var quote := LiveLotQuote.compute(request)
		var codes: Array[StringName] = []
		for issue: Dictionary in quote.get("unacknowledged", []):
			codes.append(StringName(str(issue.get("code", ""))))
		if not codes.is_empty():
			request["acknowledged"] = codes
			request["acknowledged_revision"] = int(quote.get("issue_revision", -1))
			quote = LiveLotQuote.compute(request)
		if not bool(quote.get("can_apply", false)):
			continue
		var before := lane.registry.get_all().map(func(one: BuildingInstance) -> StringName: return one.id)
		if CommandStack.commit(ApplyLotEditCommand.prepare(request)):
			for one: BuildingInstance in lane.registry.get_all():
				if not one.id in before:
					return one
	return null


func _points(mesh: ArrayMesh) -> int:
	var total := 0
	for i in mesh.get_surface_count():
		total = hash([total, hash((mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())])
	return total
