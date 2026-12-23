extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/scenes.gd"
## Builder drag, three rounds in one window: handler and input-to-picture times. Started like scenes.gd.

func time_drag(label: String, builder: BlockBuilder, samples: int = 120) -> void:
	for round in 3:
		await _once(label, builder, samples, round)


func _once(label: String, builder: BlockBuilder, samples: int, round: int) -> void:
	var from := handle_at(builder, 1)
	var out := handle_at(builder, 3).direction_to(from)
	move_to(from)
	await drawn(2)
	button(from, MOUSE_BUTTON_LEFT, true)
	await drawn(1)
	var by := {}
	var handler: Array[float] = []
	var visible: Array[float] = []
	var travel := 0.0
	var way := 1.0
	var tick := 0
	while visible.size() < samples and tick < samples * 12:
		tick += 1
		travel += 4.0 * way
		if travel > 80.0 or travel < 4.0:
			way = -1.0 if travel > 40.0 else 1.0
		var was := builder._preview_key
		var started := Time.get_ticks_usec()
		move_to(from + out * travel, MOUSE_BUTTON_MASK_LEFT, out * 4.0 * way)
		var handled := Time.get_ticks_usec()
		var changed := builder._preview_key != was
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if changed:
			handler.append((handled - started) / 1000.0)
			visible.append((now - started) / 1000.0)
			(by.get_or_add(builder._preview_key, []) as Array).append((handled - started) / 1000.0)
	print("RESULT %s %d handler p50 %.2f p95 %.2f visible p50 %.2f p95 %.2f" % [label, round, pct(handler, 0.5), pct(handler, 0.95), pct(visible, 0.5), pct(visible, 0.95)])
	if false:
		for key: String in by:
			var list: Array[float] = []
			list.assign(by[key])
			print("INFO %s %s" % [key.right(-10).left(150), list.map(func(v: float) -> String: return "%.0f" % v)])
		var trial: BlockPlan = builder._drag.get("trial")
		if trial != null:
			pass
	button(from + out * 40.0, MOUSE_BUTTON_LEFT, false)
	await drawn(3)
	builder.session.undo()
	await drawn(3)


var ballast: Array = []

func parts_of(builder: BlockBuilder, trial: BlockPlan) -> void:
	var sink := BlockMeshBuilder.GroundSink.new()
	BlockMeshBuilder.append(trial, sink, Vector2.ZERO)
	for size in [0, 2, 8, 32, 64]:
		if size > 0:
			var d := PackedByteArray()
			d.resize(size * 1048576)
			ballast.append(RenderingServer.get_rendering_device().storage_buffer_create(d.size(), d))
			await frames(5)
		var worst: Array = []
		var rows: Array[float] = []
		for step in 40:
			var one: Array = []
			var mesh := ArrayMesh.new()
			var sum := 0.0
			for material in sink._vertices:
				var arrays: Array = []
				arrays.resize(Mesh.ARRAY_MAX)
				arrays[Mesh.ARRAY_VERTEX] = sink._vertices[material]
				arrays[Mesh.ARRAY_NORMAL] = sink._normals[material]
				var from := Time.get_ticks_usec()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				var ms := (Time.get_ticks_usec() - from) / 1000.0
				sum += ms
				if ms > 0.8:
					one.append("%s %d v %.1f" % [material, sink._vertices[material].size(), ms])
			rows.append(sum)
			if not one.is_empty():
				worst.append(one)
			mesh = null
			await frames(1)
		var dev := RenderingServer.get_rendering_device()
		print("INFO parts ballast +%d: p50 %.2f p95 %.2f slow %d of 40 %s | mem buf %d tex %d MB" % [size, pct(rows, 0.5), pct(rows, 0.95), worst.size(), str(worst.slice(0, 2)), dev.get_memory_usage(RenderingDevice.MEMORY_BUFFERS) / 1048576, dev.get_memory_usage(RenderingDevice.MEMORY_TEXTURES) / 1048576])
