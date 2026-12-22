extends "common.gd"
## The seven performance scenes. One scene per process: scenes.gd <name>.
## cottage suburban street landscaped apartment district continuous

const SMALL := Rect2(-120, 40, 240, 140)


func run() -> void:
	var scene := arg(1)
	await start_sandbox()
	quiet_window()
	environment()
	var started := Time.get_ticks_msec()
	var subject: BuildingInstance = null
	match scene:
		"cottage":
			await add_community(SMALL, Vector2(18, 28))
			subject = build_on(lots()[0], cottage())
			await paint_cover(Rect2(-60, 90, 120, 100), TerrainBrush.Mix.FLOWERS)
		"suburban":
			await add_community(SMALL, Vector2(18, 28))
			subject = build_on(lots()[0], suburban())
			await paint_cover(Rect2(-60, 90, 120, 100), TerrainBrush.Mix.FLOWERS)
		"street", "landscaped":
			await add_community(SMALL, Vector2(18, 28))
			var built := 0
			for lot in lots():
				if built == 20:
					break
				var instance := build_on(lot, custom(built))
				if instance != null:
					built += 1
					subject = subject if subject != null else instance
			print("INFO customised buildings ", built)
			if scene == "landscaped":
				await paint_cover(Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND)
		"apartment":
			await add_community(SMALL, Vector2(36, 44))
			subject = build_on(lots()[0], apartment())
		"district":
			await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
			# Past 32 distinct designs every change rebakes them all (see "placing"), so the
			# bake waits until every building stands. Setup only; edits below are normal.
			lane.registry._bulk_load = true
			var placed := 0
			for lot in lots():
				if placed < 300 and build_on(lot, custom(placed)) != null:
					placed += 1
			lane.registry._bulk_load = false
			var began := Time.get_ticks_msec()
			lane.registry._sync_bake()
			print("INFO customised buildings %d refused %d, site/quote/commit %s ms" % [placed, _refusals, costs])
			print("RESULT district | one full rebake %d ms (what each later building change costs)" % (Time.get_ticks_msec() - began))
			subject = lane.registry.get_all()[0]
		"placing":
			await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
			for i in 24:
				subject = build_on(lots()[0], custom(i))
				if i % 8 == 7:
					var since := Time.get_ticks_msec()
					await drawn(1)
					var first := Time.get_ticks_msec() - since
					await drawn(10)
					print("RESULT placing | %d lots | buildings %d | site, quote, commit so far %s ms | next frame %d ms, ten more %d ms" % [parcels.get_count(), lane.registry.get_count(), costs, first, Time.get_ticks_msec() - since - first])
			for count in [32, 40, 64]:
				lane.registry._bulk_load = true
				while lane.registry.get_count() < count - 1:
					build_on(lots()[0], custom(lane.registry.get_count()))
				lane.registry._bulk_load = false
				lane.registry._sync_bake()
				var was: int = costs[2]
				subject = build_on(lots()[0], custom(lane.registry.get_count()))
				print("RESULT placing | building number %d: commit %d ms" % [count, costs[2] - was])
			for event: Array in [["building_placed", subject.id], ["parcel_changed", subject.parcel_id]]:
				var rows: Array = []
				for link: Dictionary in EventBus.get_signal_connection_list(event[0]):
					var target: Callable = link["callable"]
					var from := Time.get_ticks_usec()
					target.call(event[1])
					rows.append([(Time.get_ticks_usec() - from) / 1000.0, "%s.%s" % [target.get_object().get_script().get_global_name(), target.get_method()]])
				rows.sort()
				rows.reverse()
				print("RESULT placing | %s listeners at %d buildings, slowest first (ms): %s" % [event[0], lane.registry.get_count(), rows.slice(0, 4)])
			for i in 1:
				var began := Time.get_ticks_usec()
				TerrainProtection.build_mask(TerrainService.get_canvas())
				print("RESULT placing | TerrainProtection.build_mask with %d streets: %.0f ms" % [RoadService.get_segments().size(), (Time.get_ticks_usec() - began) / 1000.0])
			return
		"continuous":
			await add_community(SMALL, Vector2(36, 44))
			subject = build_on(lots()[0], complex_property())
	if subject == null:
		print("RESULT FAIL no subject building")
		return
	var settle := Time.get_ticks_msec()
	await frames(60)
	print("INFO 60 settling frames %d ms" % (Time.get_ticks_msec() - settle))
	print("INFO setup %d ms, buildings %d, lots %d, subject at %s, terrain revision %d" % [Time.get_ticks_msec() - started,
		lane.registry.get_count(), parcels.get_count(), subject.transform.origin.snapped(Vector3.ONE * 0.1), TerrainService.get_revision()])
	var focus := subject.transform.origin
	await time_path("%s close (pitch 25, elevation 12)" % scene, rts_path(focus, 25.0, 12.0, 90.0))
	await shot("scene_%s" % scene)
	await time_path("%s district (pitch 50, elevation 220)" % scene, rts_path(Vector3.ZERO, 50.0, 220.0, 60.0))
	if scene in ["district", "landscaped"]:
		await shot("scene_%s_high" % scene)
	var opening := Time.get_ticks_msec()
	var builder := lane.open_builder(subject)
	print("RESULT open | %s | Build opens on the standing building in %d ms" % [scene, Time.get_ticks_msec() - opening])
	await frames(30)
	builder.pitch = 0.45
	builder.distance = 34.0
	builder._aim()
	builder._update_hover()
	await frames(3)
	await time_drag(scene, builder, 240 if scene == "continuous" else 120)
	if scene in ["continuous", "suburban"]:
		await shot("scene_%s_builder" % scene)
	if scene == "continuous":
		await _history(builder)
	await time_path("%s builder orbit (pitch 0.12 rad, 16 m)" % scene, func(t: float) -> void:
		builder.pitch = 0.12
		builder.distance = 16.0
		builder.yaw = t * TAU * 0.5
		builder._aim())
	if scene == "cottage":
		await shot("scene_cottage_low")
	memory(scene)
	builder.close()


## 60 resizes as separate gestures, then undo to the start and redo, one key per frame.
func _history(builder: BlockBuilder) -> void:
	var session := builder.session
	for i in 60:
		var part: Dictionary = session.selected_mass()
		session.set_mass(session.selected, {"w": float(part["w"]) + (0.5 if i % 2 == 0 else -0.5), "floors": 2 + i % 3})
		await frames(1)
	var target := session.plan.to_dict()
	for step: Array in [["undo", false], ["redo", true]]:
		var times: Array[float] = []
		for i in 60:
			var was := builder._model.mesh
			var started := Time.get_ticks_usec()
			var event := InputEventKey.new()
			event.keycode = KEY_Z
			event.physical_keycode = KEY_Z
			event.pressed = true
			event.ctrl_pressed = true
			event.shift_pressed = step[1]
			get_tree().root.push_input(event, true)
			await RenderingServer.frame_post_draw
			if builder._model.mesh != was:
				times.append((Time.get_ticks_usec() - started) / 1000.0)
		print("RESULT history | %s | key-to-visible p50 %.2f p95 %.2f max %.2f ms | samples %d" % [step[0], pct(times, 0.5), pct(times, 0.95), pct(times, 1.0), times.size()])
	check(session.plan.to_dict() == target, "60 undo then 60 redo returns the same plan")
