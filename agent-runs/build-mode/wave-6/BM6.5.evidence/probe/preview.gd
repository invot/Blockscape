extends "gate.gd"
## Is the building shown in the builder always the one meant? preview.gd <moves of the long drag>
## A wall dragged with the mouse, undo, redo, style cards looked at and chosen, the builder closed
## and opened again: the shown mesh against a fresh one. Then memory over one long drag.

const BlockStyles := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockStyles.gd")

var compared := 0


func run() -> void:
	await setup(Rect2(-90, -90, 180, 170), Vector2(26, 34))
	var free := lots()
	var homes: Array[BuildingInstance] = []
	for i in 2:
		homes.append(build_on(free[i * 3 + 1], design("House", [[Rect2(0, 0, 10 + i * 2, 7), 0, 2 + i, {"roof": "gable"}]])))
	var styles := BlockStyles.ids()
	for round in 6:
		var builder := lane.open_builder(homes[round % 2])
		await frames(30)
		same_mesh(builder, "opened, round %d" % round)
		builder.session.select_mass(1)
		await frames(5)
		await drag(builder, 40, 4.0, true, "round %d drag" % round)
		await frames(3)
		same_mesh(builder, "released, round %d" % round)
		builder.session.undo()
		await frames(3)
		same_mesh(builder, "undone, round %d" % round)
		builder.session.redo()
		await frames(3)
		same_mesh(builder, "redone, round %d" % round)
		for k in 4:
			var style: StringName = styles[(round * 4 + k) % styles.size()]
			var trial_shown := builder.session.preview_action(&"set_family", {"value": style, "scope": &"building"})
			await frames(2)
			if trial_shown:
				var look := builder.session.plan.duplicate_plan() if builder.session.plan.has_method(&"duplicate_plan") else BlockPlan.from_dict(builder.session.plan.to_dict())
				check(marks(builder._model.mesh) != marks(BlockMeshBuilder.build_on_ground(look, [] as Array[PackedVector2Array])) or k == 0, "round %d: the card %s changes the picture" % [round, style])
			builder.session.clear_preview()
			await frames(2)
			same_mesh(builder, "card left, %s" % style)
			if k == 2:
				builder.session.request_action(&"set_family", {"value": style, "scope": &"building"})
				await frames(3)
				same_mesh(builder, "style %s chosen" % style)
				builder.session.undo()
				await frames(3)
				same_mesh(builder, "style undone")
				builder.session.redo()
				await frames(3)
				same_mesh(builder, "style redone")
		await drag(builder, 12, 5.0, false, "broken off")
		await key(KEY_ESCAPE)
		await frames(3)
		same_mesh(builder, "after Escape in a drag, round %d" % round)
		check(builder._shown.size() <= BlockBuilder.KEEP_SHOWN, "at most eight are kept: %d" % builder._shown.size())
		builder.close()
		await frames(5)
		check(builder._shown.is_empty(), "none is kept after closing")
	# one long drag
	var builder := lane.open_builder(homes[1])
	await frames(30)
	builder.session.select_mass(1)
	await frames(5)
	var from := handle_at(builder, 1)
	var out := handle_at(builder, 3).direction_to(from)
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	var made := 0
	var last := ""
	for i in int(arg(1, "3000")):
		var far := 40.0 + 40.0 * sin(i * 0.11)
		move_to(from + out * far, MOUSE_BUTTON_MASK_LEFT, out)
		await frames(1)
		if builder._preview_key != last:
			last = builder._preview_key
			made += 1
		if i % 500 == 100:
			print("INFO move %d: %d previews, kept %d, objects %d, memory %.1f MB, meshes on the card %.1f MB, all video %.1f MB" % [i, made, builder._shown.size(), Performance.get_monitor(Performance.OBJECT_COUNT), OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	button(from + out * 40.0, MOUSE_BUTTON_LEFT, false)
	await frames(5)
	same_mesh(builder, "after the long drag")
	builder.close()
	await frames(60)
	print("INFO closed: kept %d, objects %d, memory %.1f MB, meshes on the card %.1f MB" % [builder._shown.size(), Performance.get_monitor(Performance.OBJECT_COUNT), OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0])
	print("RESULT preview: %d meshes compared, %d faults" % [compared, faults])


func drag(builder: BlockBuilder, moves: int, step: float, release: bool, what: String) -> void:
	var from := handle_at(builder, 1)
	var out := handle_at(builder, 3).direction_to(from)
	move_to(from)
	await frames(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	var seen := {}
	for i in moves:
		var far := step * (i if i < moves / 2 else moves - i) + 2.0
		move_to(from + out * far, MOUSE_BUTTON_MASK_LEFT, out * step)
		await frames(1)
		seen[builder._preview_key] = true
		same_mesh(builder, "%s, move %d" % [what, i])
	if seen.size() < 3:
		fault("%s: the wall was not held, %d previews" % [what, seen.size()])
	if release:
		button(from + out * step * 5, MOUSE_BUTTON_LEFT, false)


func same_mesh(builder: BlockBuilder, when: String) -> void:
	var plan := builder._preview if builder._preview != null else builder.session.plan
	compared += 1
	if marks(builder._model.mesh) != marks(BlockMeshBuilder.build_on_ground(plan, [] as Array[PackedVector2Array])):
		fault("%s: another building is shown than the plan's" % when)


func marks(mesh: Mesh) -> int:
	var all := []
	for i in (mesh.get_surface_count() if mesh != null else 0):
		var arrays := mesh.surface_get_arrays(i)
		all.append([hash(arrays[Mesh.ARRAY_VERTEX]), hash(arrays[Mesh.ARRAY_COLOR]), hash(arrays[Mesh.ARRAY_TEX_UV]), mesh.surface_get_material(i).get_instance_id() if mesh.surface_get_material(i) != null else 0])
	return hash(all)
