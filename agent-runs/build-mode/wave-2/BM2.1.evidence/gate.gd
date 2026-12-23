extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM2.1 final gate, scripted input in the real window. Modes: sites (ten families, three
## sizes, on a slope, pulled and built with the mouse, saved and reloaded), title (the
## stand-alone builder), scale (150 %), creator (the three stock designs on their zone).

const STEPS := {"small": [Vector2(-1.5, -1.5), 1], "medium": [Vector2(2, 1), 2], "tall": [Vector2(2, 2), 6]}


func run() -> void:
	match arg(1):
		"title":
			await _title()
		"scale":
			await _scale()
		"creator":
			await _creator()
		"base":
			await _base()
		"again":
			await _again()
		"shimmer":
			await _shimmer()
		_:
			await _sites()


## A steady fall of `grade` along x and half that along z.
func slope(grade: float) -> void:
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var size := canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(size * size)
	for z in size:
		for x in size:
			var at := canvas.pixel_to_world(x, z)
			values[z * size + x] = 12.0 + at.x * grade + at.y * grade * 0.5
	canvas.set_height_region(Rect2i(0, 0, size, size), values)
	canvas.flush_all()
	await frames(60)


func view_at(builder: BlockBuilder, yaw: float, pitch: float, distance: float, at: Vector3) -> void:
	builder.yaw = yaw
	builder.pitch = pitch
	builder.distance = distance
	builder.target = at
	builder._aim()
	await frames(8)


func drag(from: Vector2, to: Vector2) -> void:
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	for i in range(1, 9):
		move_to(from.lerp(to, i / 8.0), 1, (to - from) / 8.0)
		await frames(1)
	button(to, MOUSE_BUTTON_LEFT, false)
	await frames(4)


func seen(builder: BlockBuilder, plan_at: Vector3) -> Vector2:
	return builder.camera.unproject_position(builder._world(plan_at)) / builder._stretch() + builder.global_position


## Pull the dots of the starter house to `size` metres and `floors`.
func pull(builder: BlockBuilder, grow: Vector2, floors: int) -> void:
	for turn: Array in [[1, Vector3(grow.x, 0, 0)], [0, Vector3(0, 0, -grow.y)]]:
		for handle: Dictionary in builder._handles:
			if int(handle["dir"]) == turn[0]:
				await drag(seen(builder, handle["at"]), seen(builder, handle["at"] + turn[1]))
				break
	for attempt in 8:
		var now := int(builder.session.selected_mass().get("floors", 0))
		if now == floors:
			break
		builder.frame_building()
		await frames(10)
		for handle: Dictionary in builder._handles:
			if int(handle["dir"]) == 4:
				var step := Vector3.UP * builder.session.plan.level_height(maxi(1, now)) * clampi(floors - now, -2, 2)
				await drag(seen(builder, handle["at"]), seen(builder, handle["at"] + step))
				break


func _sites() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = true
	await slope(0.06)
	await add_community(Rect2(-150, 30, 300, 150), Vector2(18, 28))
	var free := lots()
	print("INFO lots ", free.size())
	var hud := BlockBuilderHud.find_registered()
	var n := 0
	var plans := {}
	var shell_points := {}
	for id: StringName in BlockSession.Styles.ids():
		for size: String in STEPS:
			var builder: BlockBuilder = null
			while builder == null and n < free.size():
				builder = lane.open_builder(null, free[n].id)
				n += 1
			if builder == null:
				check(false, "no lot left for %s %s" % [id, size])
				continue
			await frames(10)
			hud = BlockBuilderHud.find_registered()
			var session := builder.session
			session.request_action(&"new_building")
			session.select_mass(1)
			hud.show_tab(&"style")
			await frames(12)
			if hud._style.cards.has(id):
				(hud._inspector_scroll as ScrollContainer).ensure_control_visible(hud._style.cards[id])
				await frames(3)
				await click((hud._style.cards[id] as Button).get_global_rect().get_center())
			check(session.get_snapshot()["family"] == id, "%s %s: card clicked" % [id, size])
			session.select_mass(1)
			builder.frame_building()
			await frames(10)
			await pull(builder, STEPS[size][0], STEPS[size][1])
			var part := session.selected_mass()
			if part.is_empty():
				check(false, "%s %s: nothing selected" % [id, size])
				continue
			print("INFO %s %s %.1f x %.1f, %d floors, cost %d, %s" % [id, size, part["w"], part["d"], part["floors"], session.get_snapshot()["cost_cents"] / 100, session.site_status.get("text", "")])
			check(int(part["floors"]) == STEPS[size][1], "%s %s: floors pulled" % [id, size])
			# Look at the entrance and the base from the street.
			var door := session.plan.auto_door()
			var rect := session.plan.rect_of(door.x, door.z)
			session.selected = 0
			session.changed.emit()
			move_to(Vector2(1000, 30))
			var far := 9.0 if size != "tall" else 26.0
			var high := 1.4 if size != "tall" else 9.0
			var centre := builder._world(Vector3(rect.get_center().x, high, rect.position.y))
			var front := (builder._world(Vector3(0, 0, -1)) - builder._world(Vector3.ZERO)).normalized()
			for guess in 24:
				builder.yaw = TAU * guess / 24.0
				builder.pitch = 0.16
				builder.distance = far
				builder.target = centre
				builder._aim()
				var out := builder.camera.global_position - centre
				out.y = 0
				if out.normalized().dot(front) > 0.9 and out.normalized().cross(front).y > 0.1:
					break
			await frames(12)
			await shot("s_%s_%s" % [id, size])
			var preview := BuildingShellBuilder.build_mesh(session.blueprint())
			var before := lane.registry.get_all().size()
			await key(KEY_ENTER)
			if builder.is_open():
				await key(KEY_ENTER)
			await frames(4)
			var stands := lane.registry.get_all().size() == before + 1
			check(stands and not builder.is_open(), "%s %s: built (%s)" % [id, size, session.site_status.get("text", "")])
			if stands:
				var one: BuildingInstance = lane.registry.get_all()[-1]
				plans[one.id] = one.blueprint.to_dict()
				shell_points[one.id] = digest(BuildingShellBuilder.build_mesh(one.blueprint))
				check(shell_points[one.id] == digest(preview), "%s %s: stands as previewed" % [id, size])
			else:
				builder.close()
	await frames(40)
	await tour("before")
	print("INFO save ", SaveService.save_slot(&"gate"))
	print("INFO load ", SaveService.load_slot(&"gate"))
	await frames(40)
	var same := 0
	for one: BuildingInstance in lane.registry.get_all():
		if plans.has(one.id) and BuildDraftStore.digest(one.blueprint) == BuildDraftStore.digest(plans[one.id]) \
				and digest(BuildingShellBuilder.build_mesh(one.blueprint)) == shell_points[one.id]:
			same += 1
	check(same == plans.size(), "%d of %d buildings equal after reload" % [same, plans.size()])
	await tour("after")
	# Reopen a standing one, lock, restyle, resize, shuffle, undo, apply.
	if lane.registry.get_all().is_empty():
		return
	EventBus.action_requested.emit(&"edit_shell", lane.registry.get_all()[1])
	await frames(20)
	var editor: BlockBuilder = lane.get_builder()
	var s := editor.session
	check(s.get_snapshot()["at_baseline"], "a reloaded building opens unchanged")
	var start := s.plan.to_dict()
	var bay := Vector4i(0, -1, 0, 0)
	for cell: Vector3i in s.plan.cells:
		if cell.y == 1 and s.plan.shows_wall(cell, 0):
			bay = Vector4i(cell.x, cell.y, cell.z, 0)
	s.select_mass(1)
	s.select_surface(Vector3i(bay.x, bay.y, bay.z), 0)
	check(s.request_action(&"choose", {"field": "detail", "value": &"round", "scope": &"surface"}), "a round window")
	check(s.request_action(&"lock", {"scope": &"surface"}), "locked")
	for i in 3:
		s.request_action(&"shuffle", {"scope": &"building"})
	s.request_action(&"set_family", {"value": &"victorian", "scope": &"building"})
	var wide := float(s.selected_mass()["w"])
	s.set_mass(1, {"w": wide + 2.0})
	var held := s.plan.face_of(s.surface)
	check(held.y == 1 and s.plan.detail_at(Vector3i(held.x, 1, held.z), 0, s.plan.auto_door()) == &"round", "the locked window is still round")
	await frames(12)
	await shot("s_locked")
	var changed := s.plan.to_dict()
	while s.undo():
		pass
	check(s.plan.to_dict() == start, "undo through a style change gives the building back")
	while s.redo():
		pass
	check(s.plan.to_dict() == changed, "and redo the work")
	await key(KEY_ENTER)
	if editor.is_open():
		await key(KEY_ENTER)
	await frames(6)
	check(not editor.is_open(), "applied")


func digest(mesh: ArrayMesh) -> String:
	var parts := PackedStringArray()
	for i in mesh.get_surface_count():
		parts.append((mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).to_byte_array().hex_encode().sha256_text())
	parts.sort()
	return "".join(parts).sha256_text()


func tour(tag: String) -> void:
	var step := rts_path(Vector3(0, 0, 150), 30.0, 90.0, 0.0)
	step.call(0.5)
	await frames(30)
	await shot("t_%s" % tag)


func _title() -> void:
	LaunchOptions.request(LaunchOptions.Kind.BUILDER)
	await start_main()
	await frames(30)
	var builder: BlockBuilder = lane.get_builder()
	check(builder != null and builder.is_open() and builder.session.standalone, "the title builder is open")
	var hud := BlockBuilderHud.find_registered()
	await shot("title_1")
	await click((hud._style.cards[&"craftsman"] as Button).get_global_rect().get_center())
	check(builder.session.get_snapshot()["family"] == &"craftsman", "a family by click")
	await click((hud._tool_buttons[&"box"] as Button).get_global_rect().get_center())
	var plan := builder.session.plan
	var edge := plan.bounds()
	var before := plan.masses.size()
	await drag(seen(builder, Vector3(edge.end.x + 0.2, 0, edge.end.y - 1.0)), seen(builder, Vector3(edge.end.x + 5.0, 0, edge.end.y - 5.5)))
	print("INFO parts %s" % [builder.session.plan.masses.map(func(m: Dictionary) -> Array: return [m["x"], m["z"], m["w"], m["d"], m.get("family", "")])])
	check(builder.session.plan.masses.size() == before + 1, "a box drawn with the mouse joins the house")
	await shot("title_2")
	await key(KEY_ENTER)
	check(builder.is_open(), "Enter builds nothing here")
	await key(KEY_S, true)
	await frames(6)
	check(builder.session.saved_state() == &"saved", "Ctrl+S saves it")
	await shot("title_3")


func _scale() -> void:
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(150)
	await frames(30)
	var builder: BlockBuilder = lane.open_builder(null, lots()[0].id)
	await frames(40)
	var hud := BlockBuilderHud.find_registered()
	builder.session.select_mass(1)
	for tab: StringName in [&"style", &"roof", &"exterior", &"finish"]:
		hud.show_tab(tab)
		await frames(20)
		var view := Rect2(Vector2.ZERO, get_tree().root.get_visible_rect().size)
		check(view.encloses(hud._inspector.get_global_rect()), "%s: panel inside" % tab)
		await shot("x_%s" % tab)
	builder.session.request_action(&"set_scope", {"value": &"surface"})
	for cell: Vector3i in builder.session.plan.cells:
		if builder.session.plan.shows_wall(cell, 0):
			builder.session.select_surface(cell, 0)
			break
	hud.show_tab(&"exterior")
	await frames(20)
	await shot("x_surface")
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(100)


func _creator() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = true
	await slope(0.04)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(45, 50))
	for id: StringName in BlockTemplates.CREATOR:
		var shell := BlueprintLibrary.load_blueprint(id)
		var lot: ZoneParcel = lots()[0]
		for zone in range(0, 8):
			if parcels.zone_allows_use(zone, shell.use_tag):
				lot.zone = zone
				break
		print("INFO %s use %s zone %d" % [id, shell.use_tag, lot.zone])
		var site := BlockLotSite.for_lot(shell, lot.id, lane.registry)
		if site.is_empty():
			check(false, "%s has no site" % id)
			continue
		var at: Transform3D = site["transform"]
		var request := {"blueprint": shell, "registry": lane.registry, "terrain": TerrainService, "kind": LiveLotQuote.KIND_NEW,
			"parcel_id": lot.id, "anchor": Vector2(at.origin.x, at.origin.z), "rotation": at.basis.get_euler().y, "snap": false}
		var quote := LiveLotQuote.compute(request)
		print("INFO %s issues %s" % [id, quote.get("unacknowledged", [])])
		var codes: Array[StringName] = []
		for issue: Dictionary in quote.get("unacknowledged", []):
			codes.append(StringName(str(issue.get("code", ""))))
		if not codes.is_empty():
			request["acknowledged"] = codes
			request["acknowledged_revision"] = int(quote.get("issue_revision", -1))
		check(CommandStack.commit(ApplyLotEditCommand.prepare(request)), "%s placed" % id)
		var made: BuildingInstance = lane.registry.get_all()[-1]
		EventBus.action_requested.emit(&"edit_shell", made)
		await frames(25)
		var editor: BlockBuilder = lane.get_builder()
		var s := editor.session
		await shot("c_%s_1" % id)
		var part := s.selected_mass()
		check(s.set_mass(int(part["id"]), {"w": float(part["w"]) + 2.0, "floors": int(part["floors"]) + 1}), "%s reshaped" % id)
		editor.frame_building()
		await frames(12)
		await shot("c_%s_2" % id)
		await key(KEY_ENTER)
		if editor.is_open():
			await key(KEY_ENTER)
		await frames(6)
		check(not editor.is_open(), "%s applied: '%s'" % [id, s.site_status.get("text", "")])
		if editor.is_open():
			editor.close()
		await key(KEY_Z, true)
		check(made.blueprint.has_authoring(), "%s undone" % id)


## Every family standing on a steep lot, seen from the uphill and the downhill side.
func _base() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = true
	await slope(0.12)
	await add_community(Rect2(-150, 30, 300, 150), Vector2(18, 28))
	var free := lots()
	var ids := BlockSession.Styles.ids()
	var made: Array[BuildingInstance] = []
	for i in ids.size():
		var builder: BlockBuilder = lane.open_builder(null, free[i * 3].id)
		await frames(10)
		builder.session.request_action(&"new_building")
		builder.session.request_action(&"set_family", {"value": ids[i], "scope": &"building"})
		builder.session.set_mass(1, {"w": 9.0, "d": 8.0, "floors": 2})
		await frames(4)
		if i == 0:
			builder.session.selected = 0
			builder.session.changed.emit()
			await shot("b_preview")
		await key(KEY_ENTER)
		if builder.is_open():
			await key(KEY_ENTER)
		check(not builder.is_open(), "%s stands on the slope (%s)" % [ids[i], builder.session.site_status.get("text", "")])
		if builder.is_open():
			builder.close()
		else:
			made.append(lane.registry.get_all()[-1])
	ToolService.deactivate()
	(main.get_node("%HUDLayer") if main.has_node("%HUDLayer") else main.hud).visible = false
	await frames(40)
	var camera := Camera3D.new()
	camera.fov = 45
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	for i in made.size():
		var at := made[i].transform.origin
		var low := INF
		var high := -INF
		for point in made[i].get_footprint_world():
			var y := TerrainService.get_height_at(point.x, point.y)
			low = minf(low, y)
			high = maxf(high, y)
		print("INFO %s floor %.3f, ground at its corners %.3f to %.3f" % [ids[i], at.y, low, high])
		var front := -made[i].transform.basis.z
		for side: int in [-40, 40]:
			var eye := at + front.rotated(Vector3.UP, deg_to_rad(side)) * 13.0
			eye.y = maxf(TerrainService.get_height_at(eye.x, eye.z) + 1.7, at.y + 1.2)
			camera.look_at_from_position(eye, at + Vector3.UP * 1.4)
			await frames(12)
			await shot("b_%s_%d" % [ids[i], side])


## Flicker of wall materials while the camera creeps sideways, as shipped and with
## mipmaps made here: mean over pixels of the brightness range across 12 frames (0-255).
func _shimmer() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(640, 360)
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 150, 0)
	view.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 40
	view.add_child(cam)
	cam.current = true
	var wall := MeshInstance3D.new()
	var box := BoxMesh.new()
	view.add_child(wall)
	wall.mesh = box
	for id: StringName in [&"bm_brick_red", &"bm_lap_sky", &"bm_panel_charcoal", &"bm_shake_sage", &"bm_corrugated_rust", &"bm_stucco_cream"]:
		for far: float in [40.0, 90.0, 180.0]:
			box.size = Vector3(far * 0.8, far * 0.5, 1)
			var row := "%s at %d m:" % [id, far]
			for mips: bool in [false, true]:
				var material: StandardMaterial3D = BuildingMaterials.surface(id).duplicate()
				if mips:
					for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS]:
						var texture := material.get_texture(slot)
						if texture != null:
							var image := texture.get_image()
							if image.is_compressed():
								image.decompress()
							image.generate_mipmaps(slot == BaseMaterial3D.TEXTURE_NORMAL)
							material.set_texture(slot, ImageTexture.create_from_image(image))
				wall.material_override = material
				var low := PackedByteArray()
				var high := PackedByteArray()
				for step in 12:
					cam.look_at_from_position(Vector3(step * 0.03, step * 0.02, -far), Vector3(step * 0.03, step * 0.02, 0))
					await frames(2)
					await drawn(1)
					var picture := view.get_texture().get_image()
					picture.convert(Image.FORMAT_L8)
					var data := picture.get_data()
					if step == 0:
						low = data.duplicate()
						high = data.duplicate()
						if far > 80 and far < 100:
							view.get_texture().get_image().save_png("%s/m_%s_%s.png" % [out_dir, id, mips])
					for i in data.size():
						low[i] = mini(low[i], data[i])
						high[i] = maxi(high[i], data[i])
				var total := 0
				for i in low.size():
					total += high[i] - low[i]
				row += "  %s %.1f" % ["with mipmaps" if mips else "as shipped", float(total) / low.size()]
			print("INFO ", row)


## Round 2: an old building, the refusal to remove a ground floor, and repaired doors.
func _again() -> void:
	await start_sandbox(false)
	EconomyManager.is_infinite_funds = true
	await add_community(Rect2(-150, 30, 300, 150), Vector2(36, 40))
	var suite: Object = load("res://tests/test_bm2_1_c.gd").new()
	var stored: Dictionary = suite._wave1()
	var old := build_on(lots()[0], BlockPlan.from_dict(stored))
	check(old != null, "the Wave 1 building stands")
	if old != null:
		var id := old.id
		SaveService.save_slot(&"old")
		SaveService.load_slot(&"old")
		await frames(40)
		for one: BuildingInstance in lane.registry.get_all():
			if one.id == id:
				old = one
		var stood := digest(BuildingShellBuilder.build_mesh(old.blueprint))
		var kept := old.blueprint.to_dict()
		EventBus.action_requested.emit(&"edit_shell", old)
		await frames(30)
		var editor: BlockBuilder = lane.get_builder()
		var s := editor.session
		check(s.plan.to_dict() == BlockPlan.from_dict(stored).to_dict(), "old: its stored plan is unchanged after save, load and opening")
		check(s.get_snapshot()["at_baseline"] and s.plan.gen == 0, "old: opens unchanged, on the old rules")
		check(suite._mesh_of(s.plan) == suite.WAVE1_MESH, "old: draws exactly as Wave 1 drew it")
		await shot("r_old_open")
		await key(KEY_ESCAPE)
		await key(KEY_ESCAPE)
		if editor.is_open():
			editor.close()
		await frames(6)
		check(old.blueprint.to_dict() == kept and digest(BuildingShellBuilder.build_mesh(old.blueprint)) == stood, "old: closing without a change leaves it alone")
		EventBus.action_requested.emit(&"edit_shell", old)
		await frames(20)
		editor = lane.get_builder()
		s = editor.session
		var part := s.selected_mass()
		check(s.set_mass(int(part["id"]), {"w": float(part["w"]) + 1.0}), "old: resized")
		check(s.plan.gen == 0, "old: a resize keeps the old rules")
		await frames(10)
		await shot("r_old_wider")
		await key(KEY_ENTER)
		if editor.is_open():
			await key(KEY_ENTER)
		await frames(6)
		check(not editor.is_open(), "old: applied")
		if editor.is_open():
			editor.close()
		await key(KEY_Z, true)
		check(old.blueprint.to_dict() == kept, "old: undone in the district")
	# Removing the ground floor, by key and by button.
	var builder: BlockBuilder = lane.open_builder(null, lots()[0].id)
	await frames(12)
	var session := builder.session
	session.request_action(&"new_building")
	session.request_action(&"set_family", {"value": &"brick", "scope": &"building"})
	session.set_mass(1, {"w": 9.0, "d": 8.0, "floors": 2})
	session.add_mass(&"box", Rect2(1, 1, 5, 5), 2)
	session.select_mass(1)
	await frames(12)
	var was := session.plan.to_dict()
	var said: Array = []
	session.message_posted.connect(func(a: Variant = null, _b: Variant = null) -> void: said.append(a))
	await key(KEY_DELETE)
	check(session.plan.to_dict() == was, "ground: Delete key changes nothing")
	print("INFO said ", said)
	await shot("r_refused_key")
	said.clear()
	await frames(400)
	print("INFO button found ", await press_button("Delete"))
	check(session.plan.to_dict() == was, "ground: Delete button changes nothing")
	print("INFO said ", said)
	await shot("r_refused_button")
	await pull(builder, Vector2(1.5, 0), 2)
	check(session.plan.to_dict() != was, "ground: a dot still pulls the ground part wider")
	await key(KEY_Z, true)
	check(session.plan.to_dict() == was, "ground: Ctrl+Z takes it back")
	builder.close()
	# Repaired doors, close up.
	var n := 0
	for row: Array in [[&"commercial", &"shop"], [&"urban", &"shop"], [&"cottage", &"round"], [&"civic", &"blank"], [&"porch", &""], [&"storefront", &""]]:
		builder = lane.open_builder(null, lots()[0].id)
		await frames(12)
		session = builder.session
		if row[0] == &"porch" or row[0] == &"storefront":
			session.load_design(&"stock_terrace_porch" if row[0] == &"porch" else &"stock_corner_storefront")
			if row[0] == &"porch":
				session.set_mass(1, {"w": 6.0})
			else:
				var box := session.plan.bounds()
				session.add_mass(&"box", Rect2(box.end.x, box.position.y, 4, 5))
				session.request_action(&"restore_automatic", {"scope": &"building"})
		else:
			session.request_action(&"new_building")
			session.request_action(&"set_family", {"value": row[0], "scope": &"building"})
			session.set_mass(1, {"w": 8.0, "d": 7.0, "floors": 2})
			for cell: Vector3i in session.plan.cells.keys():
				if cell.y == 0 and session.plan.shows_wall(cell, 0):
					session.select_surface(cell, 0)
					session.request_action(&"choose", {"field": "detail", "value": row[1], "scope": &"surface"})
					session.request_action(&"lock", {"scope": &"surface"})
		session.selected = 0
		session.changed.emit()
		var door := session.plan.auto_door()
		var rect := session.plan.rect_of(door.x, door.z)
		var out: Vector2 = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)][door.w]
		var at := rect.get_center() + out * rect.size * 0.5
		var spot := builder._world(Vector3(at.x, 1.6, at.y))
		builder.set_process(false)
		(main.get_node("%HUDLayer") if main.has_node("%HUDLayer") else main.hud).visible = false
		await view_at(builder, builder.yaw, 0.2, 11.0, spot)
		var ahead := builder._world(Vector3(at.x + out.x, 1.6, at.y + out.y)) - spot
		builder.camera.look_at_from_position(spot + ahead * 6.0 - ahead.rotated(Vector3.UP, PI / 2) * 2.0 + Vector3.UP * 0.2, spot)
		await shot("r_door_%d" % n)
		n += 1
		print("INFO ", row, " can build ", session.get_snapshot()["can_build"], " ", session.get_snapshot()["build_reason"])
		builder.close()
		await frames(4)
