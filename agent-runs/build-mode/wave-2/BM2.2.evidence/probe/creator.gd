extends "gallery.gd"
## The three creator designs: left as authored, right as the blocks a building stands in.
## args: <prefix>


func _go() -> void:
	_stage()
	for id: StringName in BlockTemplates.CREATOR:
		var row := Node3D.new()
		view.add_child(row)
		var blocks := BlueprintLibrary.load_blueprint(id)
		var authored := blocks.duplicate_blueprint()
		authored.blocks = {}
		var x := 0.0
		var top := 0.0
		for shell: BuildingBlueprint in [blocks, authored]:
			var body := MeshInstance3D.new()
			body.mesh = BuildingShellBuilder.build_mesh(shell)
			var box := body.mesh.get_aabb()
			body.position = Vector3(x - box.position.x, 0, -box.position.z)
			row.add_child(body)
			x += box.size.x + 5.0
			top = maxf(top, box.end.y)
			var plan := BlockPlan.from_dict(shell.blocks) if not shell.blocks.is_empty() else null
			if plan != null:
				var again := plan.compile(id)
				print("INFO %s kind=%s openings authored=%d blocks=%d parts=%d rows=%d cost %d -> %d" % [id,
					BlueprintLibrary.shell_kind(shell), shell.opening_count(), again.opening_count(), plan.masses.size(),
					plan.overrides.size(), shell.calculate_base_cost() / 100, again.calculate_base_cost() / 100])
		var mid := Vector3(x * 0.5 - 2.5, top * 0.45, 3.0)
		var reach := maxf(x * 0.85, top * 1.5) + 4.0
		for shot in ["front", "back"]:
			look(mid + Vector3(-reach * 0.35, top * 0.2 + 1.5, -reach if shot == "front" else reach), mid, 42)
			for i in 6:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			view.get_texture().get_image().save_jpg("%s/%s_%s_%s.jpg" % [OS.get_environment("BM_OUT"), OS.get_cmdline_user_args()[1], id, shot], 0.88)
		row.queue_free()
		await get_tree().process_frame
	print("RESULT finished")
	get_tree().quit(0)
